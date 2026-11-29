//! Frame generation for the title's presents: AMD FSR 3's ([`fsr`]), fed with
//! the depth, motion vectors and camera of the title's own FidelityFX upscale
//! dispatch, noted where the title records it (`victory_hle`'s
//! `fidelityfx_tap` puts itself in front of the title's
//! `amd_fidelityfx_loader_xbox.dll`; the title's own upscaling still runs).
//!
//! Ported from VIctory-NVIDIA (29d8dbf, `streamline.rs` and
//! `streamline/fsr.rs`) without Streamline, DLSS or the menu: Series S only,
//! where the title's upscaler is FidelityFX and the interface is a plane of
//! its own (the scene plane is the colour without the interface).
//!
//! - `VICTORY_FSR_FRAMEGEN=1` turns it on (off by default).
//! - `VICTORY_FIDELITYFX_DIR`: the folder of AMD's signed
//!   `amd_fidelityfx_loader_dx12.dll` and
//!   `amd_fidelityfx_framegeneration_dx12.dll` (FidelityFX SDK 2.x).
//! - `VICTORY_FSR_FRAMEGEN_SHA256`: under Wine, whose Authenticode check may
//!   refuse AMD's signature, the SHA-256 digests (hex, comma-separated) of the
//!   two files accepted in its place. A file neither validly signed nor pinned
//!   is never loaded.

use std::path::Path;
use std::sync::atomic::{AtomicU64, Ordering::*};
use std::sync::{Arc, Mutex};

use windows::Win32::Graphics::Direct3D12::ID3D12Resource;

use crate::object::Object;

macro_rules! once {
    ($level:ident, $($arg:tt)*) => {{
        static ONCE: std::sync::Once = std::sync::Once::new();
        ONCE.call_once(|| tracing::$level!($($arg)*));
    }};
}

pub mod fsr;

// FidelityFX API upscale flags (`FFX_UPSCALE_ENABLE_*`).
pub const FFX_HIGH_DYNAMIC_RANGE: u32 = 1 << 0;
pub const FFX_DISPLAY_RESOLUTION_MOTION_VECTORS: u32 = 1 << 1;
pub const FFX_MOTION_VECTORS_JITTER_CANCELLATION: u32 = 1 << 2;
pub const FFX_DEPTH_INVERTED: u32 = 1 << 3;
pub const FFX_DEPTH_INFINITE: u32 = 1 << 4;

/// What an upscaling says of the camera, and of how to read its inputs.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Camera {
    pub jitter: [f32; 2],
    /// Multiplies the motion vectors into render pixels (FidelityFX).
    pub motion_scale: [f32; 2],
    pub render: [u32; 2],
    pub output: [u32; 2],
    pub near: f32,
    pub far: f32,
    pub fov_y: f32,
    pub reset: bool,
    /// The context's creation flags (`FFX_*` above).
    pub flags: u32,
}

/// One upscaling the title asked for: a FidelityFX `ffxDispatch` of an
/// upscale, in its own terms.
#[derive(Clone, Copy, Debug)]
pub struct Upscale {
    /// The title's command list.
    pub list: *const Object,
    /// Colour, depth, motion vectors, exposure, reactive mask, transparency
    /// and composition mask, output: the title's resource (null if none) and
    /// the FidelityFX state it is in.
    pub resources: [(*const Object, u32); 7],
    pub camera: Camera,
    pub frame_ms: f32,
}

// SAFETY: pointers to title objects that live until the list has run.
unsafe impl Send for Upscale {}

pub const COLOUR: usize = 0;
pub const DEPTH: usize = 1;
pub const MOTION: usize = 2;
pub const OUTPUT: usize = 6;

/// A loaded module, freed when dropped.
struct Library(windows_sys::Win32::Foundation::HMODULE);

impl Drop for Library {
    fn drop(&mut self) {
        // SAFETY: this owns the reference LoadLibraryExW took.
        unsafe { windows_sys::Win32::Foundation::FreeLibrary(self.0) };
    }
}

// SAFETY: a module handle.
unsafe impl Send for Library {}
// SAFETY: as above.
unsafe impl Sync for Library {}

fn wide(path: &Path) -> Vec<u16> {
    use std::os::windows::ffi::OsStrExt;
    path.as_os_str().encode_wide().chain([0]).collect()
}

/// The Authenticode signature of `path`, checked without going online; under
/// Wine, a file whose SHA-256 is pinned in `VICTORY_FSR_FRAMEGEN_SHA256` is
/// accepted when the check fails.
fn verify_signature(path: &Path) -> Result<(), String> {
    use windows_sys::Win32::Security::WinTrust::*;
    let file = wide(path);
    let mut info = WINTRUST_FILE_INFO {
        cbStruct: size_of::<WINTRUST_FILE_INFO>() as u32,
        pcwszFilePath: file.as_ptr(),
        hFile: std::ptr::null_mut(),
        pgKnownSubject: std::ptr::null_mut(),
    };
    let mut data = WINTRUST_DATA {
        cbStruct: size_of::<WINTRUST_DATA>() as u32,
        dwUIChoice: WTD_UI_NONE,
        fdwRevocationChecks: WTD_REVOKE_NONE,
        dwUnionChoice: WTD_CHOICE_FILE,
        Anonymous: WINTRUST_DATA_0 { pFile: &mut info },
        dwStateAction: WTD_STATEACTION_VERIFY,
        dwProvFlags: WTD_CACHE_ONLY_URL_RETRIEVAL | WTD_REVOCATION_CHECK_NONE,
        ..Default::default()
    };
    let mut action = WINTRUST_ACTION_GENERIC_VERIFY_V2;
    // SAFETY: filled structures that live through both calls.
    let code = unsafe { WinVerifyTrust(std::ptr::null_mut(), &mut action, (&raw mut data).cast()) };
    data.dwStateAction = WTD_STATEACTION_CLOSE;
    // SAFETY: as above; closes the state the first call opened.
    unsafe { WinVerifyTrust(std::ptr::null_mut(), &mut action, (&raw mut data).cast()) };
    if code == 0 {
        return Ok(());
    }
    let refused = format!("{} is not validly signed ({:#x})", path.display(), code as u32);
    if !crate::wine::on_wine() {
        return Err(refused);
    }
    let pins = std::env::var("VICTORY_FSR_FRAMEGEN_SHA256").unwrap_or_default();
    let pins: Vec<String> =
        pins.split(',').map(|p| p.trim().to_ascii_lowercase()).filter(|p| p.len() == 64).collect();
    if pins.is_empty() {
        return Err(format!("{refused}; under Wine, pin it with VICTORY_FSR_FRAMEGEN_SHA256"));
    }
    let digest = sha256_file(path)?;
    if pins.contains(&digest) {
        tracing::info!(
            file = %path.display(),
            sha256 = %digest,
            "FSR 3 frame generation: Wine refused the signature ({:#x}); the file's SHA-256 is pinned, loaded",
            code as u32
        );
        Ok(())
    } else {
        Err(format!("{refused}, and its SHA-256 {digest} is not pinned in VICTORY_FSR_FRAMEGEN_SHA256"))
    }
}

/// The SHA-256 of a file (BCrypt), in lower-case hex.
fn sha256_file(path: &Path) -> Result<String, String> {
    use windows_sys::Win32::Security::Cryptography::*;
    let bytes = std::fs::read(path).map_err(|e| format!("{} could not be read ({e})", path.display()))?;
    let mut algorithm: BCRYPT_ALG_HANDLE = std::ptr::null_mut();
    let name: Vec<u16> = "SHA256".encode_utf16().chain([0]).collect();
    // SAFETY: a NUL-terminated algorithm name and an out handle.
    let status = unsafe { BCryptOpenAlgorithmProvider(&mut algorithm, name.as_ptr(), std::ptr::null(), 0) };
    if status != 0 {
        return Err(format!("no SHA-256 provider ({status:#x})"));
    }
    let mut out = [0u8; 32];
    // SAFETY: an open provider, the file's bytes and a 32-byte buffer.
    let status = unsafe {
        BCryptHash(algorithm, std::ptr::null(), 0, bytes.as_ptr(), bytes.len() as u32, out.as_mut_ptr(), out.len() as u32)
    };
    // SAFETY: the provider opened above.
    unsafe { BCryptCloseAlgorithmProvider(algorithm, 0) };
    if status != 0 {
        return Err(format!("SHA-256 of {} failed ({status:#x})", path.display()));
    }
    Ok(out.iter().map(|b| format!("{b:02x}")).collect())
}

/// Whether the title's FidelityFX calls are to be noted for frame
/// generation: `victory_hle` then puts its own in front of them.
pub fn serving() -> bool {
    fsr::noting()
}

static NEXT_ID: AtomicU64 = AtomicU64::new(0);

/// The upscaling `up` asked for on the title's thread: its inputs are noted
/// on the host list behind the title's for the present after its
/// submission. Whether they were; the title's own upscaling runs either way.
pub fn upscale(up: &Upscale) -> bool {
    if !fsr::noting() {
        return false;
    }
    let why = if [COLOUR, DEPTH, MOTION, OUTPUT].iter().any(|&i| up.resources[i].0.is_null()) {
        Some("a required texture (colour, depth, motion vectors, output) is missing")
    } else if up.camera.render.contains(&0) || up.camera.output.contains(&0) {
        Some("an empty render or output size")
    } else {
        None
    };
    if let Some(why) = why {
        once!(warn, "FSR 3 frame generation: an upscaling not noted: {why}");
        return false;
    }
    let (Some(depth), Some(motion)) =
        (crate::resource::host_copy(up.resources[DEPTH].0), crate::resource::host_copy(up.resources[MOTION].0))
    else {
        once!(warn, "FSR 3 frame generation: an upscaling's depth or motion vectors have no host copy; not noted");
        return false;
    };
    let id = NEXT_ID.fetch_add(1, Relaxed) + 1;
    let noted = crate::external::mark(up.list, id);
    if noted {
        let mut pending = pending();
        pending.retain(|n| id.saturating_sub(n.id) < 16);
        pending.push(Noted { id, depth, motion, camera: up.camera, frame_ms: up.frame_ms });
    } else {
        once!(warn, "FSR 3 frame generation: the title's list records nowhere (no host list); not noted");
    }
    noted
}

/// The inputs of an upscaling for frame generation.
struct Noted {
    id: u64,
    depth: Arc<crate::resource::HostTexture>,
    motion: Arc<crate::resource::HostTexture>,
    camera: Camera,
    frame_ms: f32,
}

// SAFETY: D3D12 resources are free-threaded.
unsafe impl Send for Noted {}

/// What FSR 3 frame generation reads at a present ([`fresh_inputs`]): depth
/// and motion vectors with the D3D12 states they are in then.
pub(crate) struct Inputs {
    pub(crate) depth: (ID3D12Resource, u32),
    pub(crate) motion: (ID3D12Resource, u32),
    pub(crate) camera: Camera,
    pub(crate) frame_ms: f32,
}

static PENDING: Mutex<Vec<Noted>> = Mutex::new(Vec::new());
/// The latest upscaling submitted, and the one the last present took.
static SUBMITTED: Mutex<Option<Noted>> = Mutex::new(None);
static PRESENTED_ID: AtomicU64 = AtomicU64::new(0);

fn pending() -> std::sync::MutexGuard<'static, Vec<Noted>> {
    PENDING.lock().unwrap_or_else(|e| e.into_inner())
}

/// A host list that recorded upscaling `id` is submitted (in submission
/// order, before the present that follows it).
pub(crate) fn submitted(id: u64) {
    let noted = {
        let mut pending = pending();
        let at = pending.iter().position(|n| n.id == id);
        at.map(|i| pending.swap_remove(i))
    };
    if let Some(noted) = noted {
        let mut latest = SUBMITTED.lock().unwrap_or_else(|e| e.into_inner());
        if latest.as_ref().is_none_or(|l| l.id < noted.id) {
            *latest = Some(noted);
        }
    }
}

/// The latest upscaling submitted since the last present that took one, if
/// any (and from now on the last taken).
pub(crate) fn fresh_inputs() -> Option<Inputs> {
    let latest = SUBMITTED.lock().unwrap_or_else(|e| e.into_inner());
    let n = latest.as_ref().filter(|n| n.id > PRESENTED_ID.load(Relaxed))?;
    PRESENTED_ID.store(n.id, Relaxed);
    Some(Inputs {
        depth: (n.depth.texture.clone(), n.depth.state.load(Relaxed)),
        motion: (n.motion.texture.clone(), n.motion.state.load(Relaxed)),
        camera: n.camera,
        frame_ms: n.frame_ms,
    })
}

/// The frame-rate line's part: presents with frame generation on and off
/// (every tenth line, about every ten seconds).
pub(crate) fn line(frames: f64) {
    if let Some((on, off, failed, hudless)) = fsr::line_counts() {
        tracing::info!(
            "FSR 3 frame generation over the last lines: {on} presents with a frame generated before them, {off} without, \
             {failed} prepare dispatches failed, {hudless} given the colour without the interface ({frames:.0} frames in the last line)"
        );
    }
}
