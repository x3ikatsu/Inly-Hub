# On-device model

Qwen3-1.7B (4-bit MLX, Apache 2.0 license) is bundled into public InlyHub at build time and is **not stored in this git repository**.

On a build machine the compiled model bundle lives at:

```
InlyHub/OnDeviceModel/InlySIModel.bundle
```

The Swift sources that load and gate the model (`InlySIEngine.swift`, `InlySIMLXCompanion.swift`, `InlySIQwen3.swift`, `InlySITokenizer.swift`, `InlySIUnsureGate.swift`, and related files) are in `InlyHub/OnDeviceModel/` and are checked in.

Weights should be obtained from the official Qwen3 distribution and converted to 4-bit MLX at build time. Do not commit `.safetensors`, `.mlx`, `.gguf`, `.bin`, or the `InlySIModel.bundle` directory.
