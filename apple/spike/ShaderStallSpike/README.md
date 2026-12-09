# ShaderStallSpike

Pure ObjC/Metal probe (no MoonBit): can a time-only shader keep producing new
pixels while the **main thread** is busy?

```sh
./build.sh
./ShaderStallSpike           # presentsWithTransaction=NO (default)
./ShaderStallSpike --pwt-yes # same encode proof; present coupled to CA txn
```

Trusted metric: background serial queue renders to a twin `MTLTexture` and
hashes pixels at ~60 Hz during a 500 ms main-thread busy loop. CARenderer on
the `CAMetalLayer` is recorded for curiosity but usually sees no change
(Metal layer contents are not visible to CARenderer here).

See `/Users/kee/Workspace/mbt-platforms/mbt-motion/DESIGN.md` § Core Animation spikes, item 6.
