/// Replacements that shipped broken and are no longer shipped. A launcher
/// update only adds and overwrites files, so their `.dxil` can still be in
/// an installed folder; skipping them by name keeps the translation in use.
/// Take a name out of this list when a fixed replacement comes back.
const RETIRED: &[&str] = &[
    // Issue #16: vertex explosions on palms, plants and ground cover (v0.4.6–v0.4.8).
    "adc5c689b0552cc2.mesh",
    "89a622617919c92a.mesh",
    "a6a6702e5c2a8ba9.mesh",
    "b7a81f5b96f4ca93.mesh",
    // #663, #675: the 0.6.0 local light march leaves bright blocks in nightclub fog.
    "6697dff15287e544.compute",
];

/// Issue #109 / #123 / #31 / #63 / #80: graphics-stage replacements retired until
/// the #2811 NVIDIA `USER_ZERO` fix is wired into their `b0` reads. Opt-in via
/// `VODKA_ENABLE_FIXED_REPLACEMENTS=1` once compiled with the dynamic `ud[5].x`
/// `USER_ZERO` slot (`shader_replace::FIXED_USER_ZERO_INDEX`).
pub(crate) const FIXED_WITH_USER_ZERO: &[&str] = &[
    "64ea0f3428db6a24.pixel",
    "6539386abadf88c7.pixel",
    "43e24028d4a1faef.pixel",
    "43fc2af1f70920f1.pixel",
    "456f02b52910aabc.pixel",
    "2d0cace65bc05bb2.pixel",
    "e732a8b4bea4c0dd.vertex",
    "1d7b30217b395cd8.vertex",
    "23f70fe3863757dc.vertex",
    "25ebc92075b62822.vertex",
    "72c739b61097456d.vertex",
    "f841ad74ec6e7367.mesh",
    "5bd95fdec765c0d6.mesh",
];

pub(crate) fn fixed_replacements_enabled() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| {
        std::env::var("VODKA_ENABLE_FIXED_REPLACEMENTS")
            .ok()
            .is_some_and(|v| matches!(v.trim(), "1" | "true" | "TRUE" | "on" | "ON"))
    })
}

pub(crate) fn is_fixed_user_zero(hash: &str, stage: &str) -> bool {
    FIXED_WITH_USER_ZERO.iter().any(|entry| {
        entry
            .strip_prefix(hash)
            .and_then(|rest| rest.strip_prefix('.'))
            == Some(stage)
    })
}
