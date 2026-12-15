# Home scroll: frame times

Measured on 15 Dec 2026 on Arun's phone (Nothing A142, 120 Hz) with his own Home, profile build, using `scripts/measure_home_scroll.sh`: the app is reopened, then Home is flung up and down for 16 s, twice.

| | Frames | Over 16 ms | Worst build | Worst raster |
|---|---|---|---|---|
| Before (#195), 2 runs | 5,913 | 10 (0.17%) | 26.7 ms | 26.8 ms |
| After, 3 runs | 8,998 | 7 (0.08%) | 11.5 ms | 24.5 ms |

A typical frame takes 0.7 ms to build and 3.9 ms to raster, before and after.

**The V2 goal of zero slow frames is not met yet.** What is left is raster time, mostly one or two frames in the first fling after opening, when the compact bar's blur and the section fades draw for the first time.

The spec asked for an integration test. That would install a test build over the app or beside it on Arun's phone, which guardrail 1 forbids, so the script measures the installed app instead.
