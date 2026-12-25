### Without the regex workload (five workloads)

gzip: gzip 1.12 (-9 -n)

| build | Blood raw | Blood gzip | Rust raw | Rust gzip | Blood vs Rust (gzip) |
|---|---:|---:|---:|---:|---:|
| stock | 195257 | 60970 | 112605 | 48044 | Blood 26.9% larger |
| stock + wasm-opt -Oz | 178190 | 57904 | 105156 | 46920 | Blood 23.4% larger |
| opt-level 3 + build-std + immediate-abort | 195257 | 60970 | 109250 | 46611 | Blood 30.8% larger |
| opt-level z | 164062 | 54573 | 88161 | 35290 | Blood 54.6% larger |
| opt-level z + wasm-opt -Oz | 151549 | 51648 | 79547 | 34336 | Blood 50.4% larger |
| opt-level z + build-std + immediate-abort | 164062 | 54573 | 69536 | 28796 | Blood 89.5% larger |
| opt-level z + build-std + immediate-abort + wasm-opt -Oz | 151549 | 51648 | 63157 | 28111 | Blood 83.7% larger |

