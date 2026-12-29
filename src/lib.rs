//! Outfit Guard: registers the Luau script with VISE and passes the settings from
//! PengVIn's Mods menu to it. All outfit logic is in `scripts/outfit_guard.luau`.

use std::sync::OnceLock;
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};

use pengvin_mod::config::ConfigId;
use pengvin_mod::events::EVENT_EXCLUDE_SELF;
use pengvin_mod::{Host, LogLevel, NativeMod, Utf8, declare_mod};

const NAME: &str = "outfit-guard";
/// Settings are also re-sent this often (in ticks), so a reloaded script gets them again.
const RESEND_TICKS: u32 = 120;

struct OutfitGuard {
    host: Host,
    protect: OnceLock<ConfigId>,
    jacket: OnceLock<ConfigId>,
    since_sent: AtomicU32,
    last_sent: AtomicU32,
    ready_sub: AtomicU64,
}

fn json_string(text: &str) -> String {
    let mut out = String::from("\"");
    for c in text.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

impl OutfitGuard {
    fn register_script(&self) {
        let dir = format!("{}/scripts", self.host.mod_dir());
        let payload = format!("{{\"name\":{},\"dir\":{}}}", json_string(NAME), json_string(&dir));
        self.host.events().emit("vise:register_scripts", &payload, EVENT_EXCLUDE_SELF);
    }

    fn get(&self, id: &OnceLock<ConfigId>) -> bool {
        id.get().is_none_or(|id| self.host.config().get_bool(*id))
    }
}

unsafe extern "C" fn on_vise_ready(user: usize, _name: Utf8, _payload: Utf8) {
    let _ = std::panic::catch_unwind(|| {
        // SAFETY: `user` is the mod instance, which lives until `shutdown` has unsubscribed.
        if let Some(guard) = unsafe { (user as *const OutfitGuard).as_ref() } {
            guard.register_script();
        }
    });
}

impl NativeMod for OutfitGuard {
    fn init(host: Host) -> Result<Self, String> {
        Ok(Self {
            host,
            protect: OnceLock::new(),
            jacket: OnceLock::new(),
            since_sent: AtomicU32::new(RESEND_TICKS),
            last_sent: AtomicU32::new(u32::MAX),
            ready_sub: AtomicU64::new(0),
        })
    }

    fn register(&self, host: Host) -> Result<(), String> {
        let config = host.config();
        let protect = config
            .register_bool(
                "protect_outfits",
                "Protect saved outfits",
                "Undoes changes the game makes to your saved outfits, such as adding body armor when you change clothes at a car trunk.",
                true,
                None,
                0,
            )
            .ok_or("failed to register 'protect_outfits'")?;
        let jacket = config
            .register_bool(
                "restore_jacket",
                "Restore jacket after armor",
                "Puts your outfit's jacket back on when you take body armor off.",
                true,
                None,
                0,
            )
            .ok_or("failed to register 'restore_jacket'")?;
        let _ = self.protect.set(protect);
        let _ = self.jacket.set(jacket);

        let user = std::ptr::from_ref(self) as usize;
        if let Some(handle) = host.events().subscribe("vise:ready", on_vise_ready, user) {
            self.ready_sub.store(handle, Ordering::Release);
        }
        self.register_script();
        host.log(LogLevel::Info, "outfit-guard 0.1.3 ready");
        Ok(())
    }

    fn tick(&self, _frame: u32, _dt: f64, _player_ready: bool) {
        let (protect, jacket) = (self.get(&self.protect), self.get(&self.jacket));
        let state = u32::from(protect) | u32::from(jacket) << 1;
        let waited = self.since_sent.fetch_add(1, Ordering::Relaxed);
        if state == self.last_sent.load(Ordering::Relaxed) && waited < RESEND_TICKS {
            return;
        }
        self.last_sent.store(state, Ordering::Relaxed);
        self.since_sent.store(0, Ordering::Relaxed);
        let payload = format!(
            "{{\"name\":\"outfit_guard:config\",\"payload\":{{\"protect\":{protect},\"jacket\":{jacket}}}}}"
        );
        self.host.events().emit("vise:emit_event", &payload, EVENT_EXCLUDE_SELF);
    }

    fn shutdown(&self) {
        let handle = self.ready_sub.swap(0, Ordering::AcqRel);
        if handle != 0 {
            self.host.events().unsubscribe(handle);
        }
    }
}

declare_mod!(OutfitGuard);
