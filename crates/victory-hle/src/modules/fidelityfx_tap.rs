//! A tap on the title's own `amd_fidelityfx_loader_xbox.dll` for frame
//! generation (`victory_gpu::framegen`): the title's imports of its five
//! functions are bound to ours, which call its own; an upscale dispatch is
//! noted (depth, motion vectors, camera) before the title's own runs.
//! Nothing the title asks for is changed. Active only when frame generation
//! is loaded and the host's FidelityFX does not serve the title
//! (`super::fidelityfx`).
//!
//! Ported from VIctory-NVIDIA (29d8dbf, `modules/fidelityfx.rs`) without its
//! DLSS parts (no contexts made at other sizes, no upscaling taken over).
#![allow(non_snake_case)]
// Title code calls these through its import table.
#![allow(clippy::not_unsafe_ptr_arg_deref)]

use std::collections::HashMap;
use std::ffi::c_void;
use std::sync::Mutex;
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};

use victory_gpu::framegen::{self, Camera, Upscale};
use victory_gpu::object::Object;
use victory_loader::{ImportResolver, Provenance, Resolution};
use victory_pe::ImportSymbol;

/// The DLL the title imports the API from (it loads the upscaler itself).
pub const LOADER_DLL: &str = "amd_fidelityfx_loader_xbox.dll";

const OK: u32 = 0;
const PARAMETER: u32 = 6;

// Description types.
const CREATE_UPSCALE: u64 = 0x1_0000;
const DISPATCH_UPSCALE: u64 = 0x1_0001;

#[repr(C)]
#[derive(Clone, Copy, Debug)]
struct Header {
    kind: u64,
    next: *mut Header,
}

/// An upscaler context: flags, largest render and output sizes, a message
/// callback.
#[repr(C)]
#[derive(Clone, Copy, Debug)]
struct CreateUpscale {
    header: Header,
    flags: u32,
    max_render: [u32; 2],
    max_output: [u32; 2],
    message: usize,
}

/// A resource, its description (type, format, sizes, mips, flags, usage)
/// and the state it is in.
#[repr(C)]
#[derive(Clone, Copy, Debug)]
struct Resource {
    resource: *mut c_void,
    description: [u32; 8],
    state: u32,
}

/// One upscaling: the command list, then colour, depth, motion vectors,
/// exposure, reactive mask, transparency mask and output; jitter,
/// motion-vector scale, sizes, sharpening, frame time (ms), pre-exposure,
/// reset, camera and flags. (The C `bool`s are read as bytes.)
#[repr(C)]
#[derive(Clone, Copy, Debug)]
struct DispatchUpscale {
    header: Header,
    list: *mut c_void,
    resources: [Resource; 7],
    jitter: [f32; 2],
    motion_scale: [f32; 2],
    render_size: [u32; 2],
    upscale_size: [u32; 2],
    enable_sharpening: u8,
    sharpness: f32,
    frame_time_delta: f32,
    pre_exposure: f32,
    reset: u8,
    camera_near: f32,
    camera_far: f32,
    camera_fov_angle_vertical: f32,
    view_space_to_meters_factor: f32,
    flags: u32,
}

const _: () = assert!(size_of::<CreateUpscale>() == 0x30);
const _: () = assert!(size_of::<Resource>() == 0x30);
const _: () = assert!(size_of::<DispatchUpscale>() == 0x1b0);

type Create = unsafe extern "C" fn(*mut *mut c_void, *mut Header, *const c_void) -> u32;
type Destroy = unsafe extern "C" fn(*mut *mut c_void, *const c_void) -> u32;
/// Configure, query and dispatch.
type Call = unsafe extern "C" fn(*mut *mut c_void, *mut Header) -> u32;

/// The title's own functions, by [`NAMES`].
static ORIGINALS: [AtomicUsize; 5] = [const { AtomicUsize::new(0) }; 5];
const NAMES: [&str; 5] = ["ffxCreateContext", "ffxDestroyContext", "ffxConfigure", "ffxQuery", "ffxDispatch"];

/// An upscaler context the title made: its creation flags and largest sizes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Created {
    flags: u32,
    max_render: [u32; 2],
    max_output: [u32; 2],
}

static CONTEXTS: Mutex<Option<HashMap<usize, Created>>> = Mutex::new(None);

macro_rules! once {
    ($level:ident, $($arg:tt)*) => {{
        static ONCE: std::sync::Once = std::sync::Once::new();
        ONCE.call_once(|| tracing::$level!($($arg)*));
    }};
}

/// `VICTORY_FSR_FRAMEGEN=1` (`victory_gpu::framegen::fsr`).
pub fn framegen_asked() -> bool {
    framegen::fsr::asked_from_env()
}

/// `VICTORY_FIDELITYFX_DIR`, or a `fidelityfx` folder beside our exe.
pub fn framegen_dir() -> std::path::PathBuf {
    framegen::fsr::dir_from_env()
}

/// Loads AMD's frame generation DLLs from `dir`; whether they are in.
pub fn framegen_init(dir: &std::path::Path) -> bool {
    framegen::fsr::init(dir)
}

/// Binds the title's imports of [`LOADER_DLL`] to the functions here when
/// frame generation notes upscalings (and the host's FidelityFX does not
/// serve them), keeping what `inner` binds them to (the title's own DLL) for
/// them to call; otherwise binds as `inner` does.
pub struct Interpose<'a> {
    pub inner: &'a dyn ImportResolver,
}

impl ImportResolver for Interpose<'_> {
    fn resolve(&self, dll: &str, symbol: &ImportSymbol) -> Resolution {
        let found = self.inner.resolve(dll, symbol);
        if !dll.eq_ignore_ascii_case(LOADER_DLL) || !framegen::serving() || super::fidelityfx::serving() {
            return found;
        }
        match (&found, symbol) {
            (&Resolution::Found { address, provenance: Provenance::Title }, ImportSymbol::Name { name, .. }) => {
                match interpose(name, address) {
                    Some(ours) => Resolution::Found { address: ours, provenance: Provenance::Hle },
                    None => found,
                }
            }
            _ => found,
        }
    }
}

/// Keeps `original` as the title's `name` and gives ours, if we have one.
fn interpose(name: &str, original: usize) -> Option<usize> {
    let i = NAMES.iter().position(|n| *n == name)?;
    ORIGINALS[i].store(original, Relaxed);
    let ours = [
        ffxCreateContext as *const () as usize,
        ffxDestroyContext as *const () as usize,
        ffxConfigure as *const () as usize,
        ffxQuery as *const () as usize,
        ffxDispatch as *const () as usize,
    ][i];
    tracing::info!(name, original = format_args!("{original:#x}"), "FidelityFX: the title's import goes through ours (frame generation)");
    Some(ours)
}

fn original(i: usize) -> Option<*const ()> {
    let address = ORIGINALS[i].load(Relaxed);
    (address != 0).then_some(address as *const ())
}

fn contexts<T>(f: impl FnOnce(&mut HashMap<usize, Created>) -> T) -> T {
    let mut contexts = CONTEXTS.lock().unwrap_or_else(|e| e.into_inner());
    f(contexts.get_or_insert_with(HashMap::new))
}

extern "C" fn ffxCreateContext(context: *mut *mut c_void, desc: *mut Header, memory: *const c_void) -> u32 {
    let Some(create) = original(0) else { return PARAMETER };
    // SAFETY: the title's own function, with its arguments.
    let code = unsafe { std::mem::transmute::<*const (), Create>(create)(context, desc, memory) };
    // SAFETY: the title passes a chain of descriptions.
    let upscaler = !desc.is_null() && unsafe { (*desc).kind } == CREATE_UPSCALE;
    if !upscaler || code != OK || context.is_null() {
        return code;
    }
    // SAFETY: an upscaler description, by its type; the context was made.
    let (asked, handle) = unsafe { (desc.cast::<CreateUpscale>().read(), *context as usize) };
    let created = Created { flags: asked.flags, max_render: asked.max_render, max_output: asked.max_output };
    tracing::info!(
        context = format_args!("{handle:#x}"),
        flags = format_args!("{:#x}", created.flags),
        max_render = ?created.max_render,
        max_output = ?created.max_output,
        "FidelityFX: the title made its upscaler (frame generation notes its dispatches)"
    );
    contexts(|c| c.insert(handle, created));
    code
}

extern "C" fn ffxDestroyContext(context: *mut *mut c_void, memory: *const c_void) -> u32 {
    let Some(destroy) = original(1) else { return PARAMETER };
    if !context.is_null() {
        // SAFETY: the title passes its context.
        let handle = unsafe { *context } as usize;
        contexts(|c| c.remove(&handle));
    }
    // SAFETY: the title's own function, with its arguments.
    unsafe { std::mem::transmute::<*const (), Destroy>(destroy)(context, memory) }
}

extern "C" fn ffxConfigure(context: *mut *mut c_void, desc: *mut Header) -> u32 {
    let Some(configure) = original(2) else { return PARAMETER };
    // SAFETY: the title's own function, with its arguments.
    unsafe { std::mem::transmute::<*const (), Call>(configure)(context, desc) }
}

extern "C" fn ffxQuery(context: *mut *mut c_void, desc: *mut Header) -> u32 {
    let Some(query) = original(3) else { return PARAMETER };
    // SAFETY: the title's own function, with its arguments.
    unsafe { std::mem::transmute::<*const (), Call>(query)(context, desc) }
}

extern "C" fn ffxDispatch(context: *mut *mut c_void, desc: *mut Header) -> u32 {
    let Some(dispatch) = original(4) else { return PARAMETER };
    // SAFETY: the title's own function, with its arguments.
    let own = || unsafe { std::mem::transmute::<*const (), Call>(dispatch)(context, desc) };
    if context.is_null() || desc.is_null() {
        return own();
    }
    // SAFETY: the title passes a description and its context.
    let (kind, handle) = unsafe { ((*desc).kind, *context as usize) };
    if kind != DISPATCH_UPSCALE {
        return own();
    }
    let Some(created) = contexts(|c| c.get(&handle).copied()) else {
        once!(warn, "FidelityFX: an upscale dispatch on a context we did not see made; not noted");
        return own();
    };
    // SAFETY: an upscaling, by its type.
    let d = unsafe { desc.cast::<DispatchUpscale>().read() };
    first_dispatch(&d, &created);
    framegen::upscale(&upscale(&d, &created));
    own()
}

/// The first upscale dispatch, all of it.
fn first_dispatch(d: &DispatchUpscale, created: &Created) {
    once!(
        info,
        render = ?d.render_size,
        output = ?d.upscale_size,
        max_render = ?created.max_render,
        max_output = ?created.max_output,
        create_flags = format_args!("{:#x}", created.flags),
        flags = format_args!("{:#x}", d.flags),
        jitter = ?d.jitter,
        motion_vector_scale = ?d.motion_scale,
        near = d.camera_near,
        far = d.camera_far,
        fov = d.camera_fov_angle_vertical,
        frame_ms = d.frame_time_delta,
        reset = d.reset != 0,
        resources = ?d.resources.iter().map(|r| (r.resource as usize != 0, r.description[1], r.description[2], r.description[3], r.state)).collect::<Vec<_>>(),
        "FidelityFX: the title's first upscale dispatch (resources: present, format, width, height, state)"
    );
}

/// An upscaling in `victory_gpu::framegen`'s terms. The output size is the
/// context's largest when the dispatch names none (as FidelityFX reads it).
fn upscale(d: &DispatchUpscale, created: &Created) -> Upscale {
    let output = if d.upscale_size == [0, 0] { created.max_output } else { d.upscale_size };
    Upscale {
        list: d.list.cast::<Object>().cast_const(),
        resources: d.resources.map(|r| (r.resource.cast::<Object>().cast_const(), r.state)),
        camera: Camera {
            jitter: d.jitter,
            motion_scale: d.motion_scale,
            render: d.render_size,
            output,
            near: d.camera_near,
            far: d.camera_far,
            fov_y: d.camera_fov_angle_vertical,
            reset: d.reset != 0,
            flags: created.flags,
        },
        frame_ms: d.frame_time_delta,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::mem::offset_of;

    #[test]
    fn descriptions_lay_out_as_the_sdk() {
        assert_eq!(offset_of!(CreateUpscale, flags), 0x10);
        assert_eq!(offset_of!(CreateUpscale, max_output), 0x1c);
        assert_eq!(offset_of!(Resource, state), 0x28);
        assert_eq!(offset_of!(DispatchUpscale, list), 0x10);
        assert_eq!(offset_of!(DispatchUpscale, resources), 0x18);
        assert_eq!(offset_of!(DispatchUpscale, jitter), 0x168);
        assert_eq!(offset_of!(DispatchUpscale, render_size), 0x178);
        assert_eq!(offset_of!(DispatchUpscale, upscale_size), 0x180);
        assert_eq!(offset_of!(DispatchUpscale, enable_sharpening), 0x188);
        assert_eq!(offset_of!(DispatchUpscale, frame_time_delta), 0x190);
        assert_eq!(offset_of!(DispatchUpscale, reset), 0x198);
        assert_eq!(offset_of!(DispatchUpscale, camera_near), 0x19c);
        assert_eq!(offset_of!(DispatchUpscale, flags), 0x1ac);
    }

    struct Fixed;
    impl ImportResolver for Fixed {
        fn resolve(&self, _: &str, _: &ImportSymbol) -> Resolution {
            Resolution::Found { address: 0x1234, provenance: Provenance::Title }
        }
    }

    #[test]
    fn without_frame_generation_the_titles_own_binds() {
        let tap = Interpose { inner: &Fixed };
        let symbol = ImportSymbol::Name { hint: 0, name: "ffxDispatch".into() };
        match tap.resolve(LOADER_DLL, &symbol) {
            Resolution::Found { address, .. } => assert_eq!(address, 0x1234),
            Resolution::Missing => panic!("missing"),
        }
    }
}
