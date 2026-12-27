"""Wandelt das Bild-Text-Modell für die Beschreibungssuche in Core ML um.
Bilder: openai/clip-vit-base-patch32 (MIT), Sprache: sentence-transformers/clip-ViT-B-32-multilingual-v1 (Apache 2.0).
Aufruf: python3 tools/clip.py <Zielordner>"""
import json, os, sys, unicodedata
import torch, torch.nn as nn, torch.nn.functional as F
from huggingface_hub import hf_hub_download
from safetensors.torch import load_file
from transformers import CLIPVisionModelWithProjection, DistilBertModel

IMAGE = ("openai/clip-vit-base-patch32", "3d74acf9a28c67741b2f4f2ea7635f0aaf6f0268")
TEXT = ("sentence-transformers/clip-ViT-B-32-multilingual-v1", "58edf8cada9e398793dca955574a48cbb7f18be2")
LENGTH = 32
MEAN, STD = (0.48145466, 0.4578275, 0.40821073), (0.26862954, 0.26130258, 0.27577711)

def latin(token):
    """Für deutsche und englische Beschreibungen reichen Wortteile in lateinischer Schrift."""
    t = token.removeprefix("##")
    return all(ord(c) < 0x180 for c in unicodedata.normalize("NFC", t))

def vocabulary():
    words = open(hf_hub_download(*TEXT[:1], "vocab.txt", revision=TEXT[1]), encoding="utf-8").read().split("\n")
    if words[-1] == "": words.pop()
    special = {"[PAD]", "[UNK]", "[CLS]", "[SEP]"}
    keep = [i for i, w in enumerate(words) if w in special or (not w.startswith("[unused") and w != "[MASK]" and latin(w))]
    return [words[i] for i in keep], keep

class ImageEncoder(nn.Module):
    def __init__(self):
        super().__init__()
        self.m = CLIPVisionModelWithProjection.from_pretrained(IMAGE[0], revision=IMAGE[1], attn_implementation="eager").eval()
        self.register_buffer("mean", torch.tensor(MEAN).view(1, 3, 1, 1)); self.register_buffer("std", torch.tensor(STD).view(1, 3, 1, 1))
    def forward(self, image):
        # Core ML liefert Farbwerte von 0 bis 1.
        return F.normalize(self.m(pixel_values=(image - self.mean) / self.std).image_embeds, dim=-1)

class TextEncoder(nn.Module):
    def __init__(self, keep):
        super().__init__()
        self.m = DistilBertModel.from_pretrained(TEXT[0], revision=TEXT[1], attn_implementation="eager").eval()
        table = self.m.embeddings.word_embeddings.weight.data[keep].clone()
        self.m.embeddings.word_embeddings = nn.Embedding.from_pretrained(table)
        self.dense = nn.Linear(768, 512, bias=False)
        self.dense.weight.data = load_file(hf_hub_download(TEXT[0], "2_Dense/model.safetensors", revision=TEXT[1]))["linear.weight"]
    def forward(self, ids, mask):
        e = self.m.embeddings
        x = e.LayerNorm(e.word_embeddings(ids) + e.position_embeddings.weight[:LENGTH].unsqueeze(0))
        wall = (1 - mask).view(1, 1, 1, LENGTH) * -1e4
        for b in self.m.transformer.layer:
            a, n, d = b.attention, a_heads, 768 // a_heads
            q, k, v = [f(x).view(1, LENGTH, n, d).transpose(1, 2) for f in (a.q_lin, a.k_lin, a.v_lin)]
            w = torch.softmax(q @ k.transpose(2, 3) / d ** 0.5 + wall, dim=-1)
            x = b.sa_layer_norm(a.out_lin((w @ v).transpose(1, 2).reshape(1, LENGTH, 768)) + x)
            x = b.output_layer_norm(b.ffn.lin2(F.gelu(b.ffn.lin1(x))) + x)
        m = mask.view(1, LENGTH, 1)
        return F.normalize(self.dense((x * m).sum(1) / m.sum(1)), dim=-1)
a_heads = 12

def main(out):
    import coremltools as ct, coremltools.optimize.coreml as cto, numpy as np
    os.makedirs(out, exist_ok=True)
    words, keep = vocabulary()
    open(f"{out}/clip-woerter.txt", "w", encoding="utf-8").write("\n".join(words))
    config = cto.OptimizationConfig(global_config=cto.OpLinearQuantizerConfig(mode="linear_symmetric", weight_threshold=2048))
    def save(model, inputs, name):
        with torch.no_grad(): traced = torch.jit.trace(model, tuple(torch.zeros(i[1]) if i[0] == "image" else torch.ones(i[1]) if i[0] == "mask" else torch.zeros(i[1], dtype=torch.int32) for i in inputs))
        spec = [ct.ImageType(name="image", shape=i[1], scale=1 / 255) if i[0] == "image" else ct.TensorType(name=i[0], shape=i[1], dtype=np.float32 if i[0] == "mask" else np.int32) for i in inputs]
        ml = ct.convert(traced, inputs=spec, outputs=[ct.TensorType(name="vector", dtype=np.float32)], minimum_deployment_target=ct.target.iOS17, compute_precision=ct.precision.FLOAT16)
        cto.linear_quantize_weights(ml, config).save(f"{out}/{name}.mlpackage")
    save(ImageEncoder(), [("image", (1, 3, 224, 224))], "ClipBild")
    save(TextEncoder(keep), [("ids", (1, LENGTH)), ("mask", (1, LENGTH))], "ClipText")
    print("Wörter:", len(words))

if __name__ == "__main__": main(sys.argv[1])
