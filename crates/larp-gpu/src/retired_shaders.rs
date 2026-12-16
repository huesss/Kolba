/// Replacements that shipped broken and are no longer shipped. A launcher
/// update only adds and overwrites files, so their `.dxil` can still be in
/// an installed folder; skipping them by name keeps the translation in use.
/// Take a name out of this list when a fixed replacement comes back.
const RETIRED: &[&str] = &[
    // Issue #16: vertex explosions on palms, plants and ground cover (v0.4.6–v0.4.8).
    "adc5c689b0552cc2.mesh",
    "89a622617919c92a.mesh",
    "a6a6702e5c2a8ba9.mesh",
    // R19: fixed with NVIDIA USER_ZERO (Other(266)) + [earlydepthstencil] on opaque 43e24028:
    // "64ea0f3428db6a24.pixel", "6539386abadf88c7.pixel", "43e24028d4a1faef.pixel",
    // "43fc2af1f70920f1.pixel", "456f02b52910aabc.pixel", "2d0cace65bc05bb2.pixel",
    // "e732a8b4bea4c0dd.vertex", "f841ad74ec6e7367.mesh", "5bd95fdec765c0d6.mesh",
    // R18: fixed with NVIDIA USER_ZERO (ud[2 + ud[3].w]): "1d7b30217b395cd8.vertex",
    // R18: fixed with NVIDIA USER_ZERO (ud[2 + ud[3].w]): "23f70fe3863757dc.vertex",
    // R18: fixed with NVIDIA USER_ZERO (ud[2 + ud[3].w]): "25ebc92075b62822.vertex",
    // R18: fixed with NVIDIA USER_ZERO (ud[2 + ud[3].w]): "72c739b61097456d.vertex",
    // #663, #675: the 0.6.0 local light march leaves bright blocks in nightclub fog.
    "6697dff15287e544.compute",
];
