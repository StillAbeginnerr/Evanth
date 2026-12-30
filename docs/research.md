# Research

## Reducing a local model's RAM use on an 8 GB Mac (free methods)

Researched 2026-12-11, for running a local model for Jarvis on an M1 with 8 GB of unified memory. Everything here
is a setting or a free tool; nothing needs buying.

A local model's memory goes on three things:

- **The model's weights:** roughly the number of parameters × the bits per weight ÷ 8.
- **The context memory (KV cache):** this grows with every token of conversation the model holds.
- **Working buffers:** usually a few hundred MB.

On 8 GB, the weights and the context memory are where the savings are. Biggest savings first.

### 1. Keep the context short (often the biggest win)

- **What it costs:** a typical 4B model needs about 150 KB of context memory per token, at standard 16-bit
  precision. That's about 1.2 GB at 8,000 tokens and about 4.7 GB at 32,000. A large default context can cost more
  than the model itself.
- **The fix:** set the context to 4,000–8,000 tokens (`-c 8192` in llama.cpp) instead of the model's maximum.
- **For Jarvis:** a long system prompt and many tool definitions use up context on every request. Trimming them
  saves memory and speeds up every reply.

### 2. Compress the context memory

- In llama.cpp, `--cache-type-k q8_0 --cache-type-v q8_0` stores the context at 8 bits instead of 16. That halves
  its size with almost no loss in quality. It needs flash attention turned on (`-fa`).
- 4-bit (`q4_0`) saves more, but answers get noticeably worse on long conversations.

### 3. Use a smaller weight quantization

| Bits per weight | Example quant | Weights of a 4B model | Quality                      |
| --------------- | ------------- | --------------------- | ---------------------------- |
| 8               | Q8_0          | about 4.2 GB          | near original                |
| about 4.5       | Q4_K_M        | about 2.4 GB          | the usual sweet spot         |
| about 3.5       | Q3_K_M / IQ3  | about 1.9 GB          | slightly worse               |
| about 2.5       | IQ2           | about 1.4 GB          | clearly worse, more mistakes |

- Quants marked "imatrix" or "UD" (unsloth's), and ones trained for quantization (labelled "QAT"), hold up better
  at low bits.
- You can make your own quant for free with llama.cpp's `llama-quantize`, if a repo doesn't offer the size you want.

### 4. Use a smaller or more efficient model

- A good 2–4B model at Q4 beats a 7B squeezed down to 2 bits, because below about 3 bits quality falls quickly.
- LFM3 1.7B is about 1 GB, and it uses less context memory because of how it's designed.

### 5. Turn off what you don't use

- **Vision:** if you only send text, don't load the vision add-on file (the `mmproj` file).
- **Parallel requests:** with llama.cpp's server, serve one request at a time (`-np 1`). Each extra slot reserves
  its own context memory.
- **Batch size:** a smaller batch (`-b 512 -ub 256`) shrinks the working buffers, at the cost of slightly slower
  reading of long prompts.
- **Speculative decoding:** a separate draft model, sometimes used to speed up replies, costs extra memory. Skip it
  on 8 GB.

### 6. Load the model only when needed

- Unload it when idle. Ollama's `keep_alive` does this, and Jarvis could load the model on demand, so its RAM is
  free the rest of the time.
- llama.cpp reads weights straight from the SSD (memory-mapping, on by default), so macOS can drop and reload them
  as needed. That's fine for occasional use but slow when memory is tight.

### 7. Stream parts of large models from the SSD

- Mixture-of-experts models, like Qwen 35B-A3B, use only a small part of themselves per word. Magnitude can stream
  those parts from the SSD instead of holding them in RAM.
- This lets a much bigger model run, but on an M1's SSD it's very slow. Useful for trying a model, not for daily use.

### 8. Free up the Mac itself

- Close Chrome and Electron apps (Slack, Discord, VS Code), which often use 2–4 GB together.
- Watch Activity Monitor → Memory → "Memory Pressure". Yellow or red means the Mac is swapping to disk and the model
  will crawl.
- **Advanced:** macOS limits how much RAM the GPU may use, by default about two-thirds to three-quarters of memory.
  `sudo sysctl iogpu.wired_limit_mb=6144` raises that limit until the next restart. This doesn't reduce what the
  model needs; it only lets the GPU use more of the 8 GB. Set it too high and macOS can freeze.

### Suggested setup for an M1 with 8 GB

- **Main:** Qwen3.5 4B at a Q4 quant (`unsloth/Qwen3.5-4B-MTP-GGUF`, `UD-Q4_K_XL`), 8,000-token context, 8-bit
  context memory and one request at a time comes to about 3.5 GB in total.
- **Fallback:** Liquid LFM3 1.7B (`LiquidAI/LFM3-1.7B-GGUF`, `QAD-Q4_0`) at about 1.5 GB in total.

### Caveats

- The flags above are llama.cpp's. Magnitude's configuration reference wasn't checked, so it isn't known which of
  these settings Magnitude exposes or under what names.
- The sizes are typical figures, not measured on an M1. The KV-cache numbers come from a standard 4B design; Qwen3.5
  may need less. Check the real total in Activity Monitor.
