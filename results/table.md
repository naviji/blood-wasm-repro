### All six workloads

gzip: gzip 1.12 (-9 -n)

| build | Blood raw | Blood gzip | Rust raw | Rust gzip | Blood vs Rust (gzip) |
|---|---:|---:|---:|---:|---:|
| stock | 231761 | 74366 | 253561 | 95432 | Blood 22.1% smaller |
| stock + wasm-opt -Oz | 204938 | 66866 | 223631 | 92387 | Blood 27.6% smaller |
| opt-level 3 + build-std + immediate-abort | 231761 | 74366 | 210478 | 82703 | Blood 10.1% smaller |
| opt-level z | 190068 | 64506 | 199452 | 74940 | Blood 13.9% smaller |
| opt-level z + wasm-opt -Oz | 171142 | 59177 | 174564 | 71258 | Blood 17.0% smaller |
| opt-level z + build-std + immediate-abort | 190068 | 64506 | 154146 | 61265 | Blood 5.3% larger |
| opt-level z + build-std + immediate-abort + wasm-opt -Oz | 171142 | 59177 | 137983 | 58949 | Blood 0.4% larger |

