### Regex row uses regex-lite (six workloads)

gzip: gzip 1.12 (-9 -n)

| build | Blood raw | Blood gzip | Rust raw | Rust gzip | Blood vs Rust (gzip) |
|---|---:|---:|---:|---:|---:|
| stock | 231761 | 74366 | 189244 | 78240 | Blood 5.0% smaller |
| stock + wasm-opt -Oz | 204938 | 66866 | 172614 | 76103 | Blood 12.1% smaller |
| opt-level 3 + build-std + immediate-abort | 231761 | 74366 | 176552 | 72663 | Blood 2.3% larger |
| opt-level z | 190068 | 64506 | 147703 | 59817 | Blood 7.8% larger |
| opt-level z + wasm-opt -Oz | 171142 | 59177 | 132591 | 57965 | Blood 2.1% larger |
| opt-level z + build-std + immediate-abort | 190068 | 64506 | 116911 | 49389 | Blood 30.6% larger |
| opt-level z + build-std + immediate-abort + wasm-opt -Oz | 171142 | 59177 | 105843 | 47505 | Blood 24.6% larger |

