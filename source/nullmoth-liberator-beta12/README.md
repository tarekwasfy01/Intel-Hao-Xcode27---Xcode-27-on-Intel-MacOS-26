# NullMoth Liberator Beta 12 translator source snapshot

This is the public `source/translator` directory from NullMoth Liberator
commit `3c1fa1ea494ca7741d9ece97d4ffa7e58b7acce8` (Beta 12, 2026-12-16), kept
for review and future integration work. `LICENSE` and `NOTICE.md` are copied
from that exact checkout.

It is not the active installer provider. The active offline provider under
`source/nullmoth/lib/arm2x86` includes helper modules and the current local
provider interface. Beta 12's published translator directory imports helper
modules that are not present in the published directory. The source remains
here so contributors can compare and port fixes without replacing a working
provider with an incomplete drop-in.

`SHA256SUMS` covers the files in this snapshot. The upstream commit and date
are recorded in `COMMIT` and `COMMIT-DATE`.
