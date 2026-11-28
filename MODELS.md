# On-device model

Public line, confirmed by Mind & Research:

IBM Granite 4.0 Micro, fine-tuned by Inly, running entirely on this iPhone, with a rule-based Basic fallback.

Apple's language model is not Inly SI's engine.

This checkout does not include the fine-tune sources or `InlySIModel.bundle`. The older loader under `InlyHub/OnDeviceModel/` stays so the Admin target still builds. It is not the public engine. Ry needs to commit the Granite fine-tune sources from his Mac.

Before build 271081 ships, re-hash `InlySIModel.bundle/model.safetensors`. Expected sha256:

`30a8de03e7aef1bf97e0be9e926fdf27860e750e835ce14bba4e38c9ac0d2692`

Do not commit `.safetensors`, `.mlx`, `.gguf`, `.bin`, or the bundle.
