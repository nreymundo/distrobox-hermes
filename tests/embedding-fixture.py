"""OpenAI-shaped stand-in for the inference server on a disposable VM.

The first stdout line is the base URL for INFERENCE_URL; requests are logged after it.
`./manage create` needs the embeddings route, because `qdrant-memory init` probes it.
"""

import hashlib
import json
import math
import random
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

DIMENSIONS = 384
MODELS = ("embed", "qwen4")


def embedding(text, dimensions):
    """A unit vector seeded by the text's hash, so equal text always embeds equally."""
    rng = random.Random(int.from_bytes(hashlib.sha256(text.encode()).digest(), "big"))
    vector = [rng.uniform(-1, 1) for _ in range(dimensions)]
    norm = math.sqrt(sum(x * x for x in vector))
    return [x / norm for x in vector]


class Handler(BaseHTTPRequestHandler):
    def _send(self, status, payload):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _not_found(self):
        self._send(404, {"error": {"message": f"Unknown path: {self.path}", "type": "invalid_request_error"}})

    def do_GET(self):
        if self.path != "/v1/models":
            self._not_found()
        else:
            self._send(200, {"object": "list", "data": [
                {"id": model, "object": "model", "created": 0, "owned_by": "fixture"} for model in MODELS]})

    def do_POST(self):
        if self.path != "/v1/embeddings":
            self._not_found()
            return
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))))
        inputs = body["input"]
        inputs = [inputs] if isinstance(inputs, str) else inputs
        tokens = sum(len(str(text).split()) for text in inputs)
        self._send(200, {"object": "list", "model": body["model"], "data": [
            {"object": "embedding", "index": index, "embedding": embedding(str(text), int(body.get("dimensions", DIMENSIONS)))}
            for index, text in enumerate(inputs)], "usage": {"prompt_tokens": tokens, "total_tokens": tokens}})

    def log_message(self, format, *args):
        print(f"{self.address_string()} {format % args}", flush=True)


server = ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1]) if len(sys.argv) > 1 else 0), Handler)
print(f"http://127.0.0.1:{server.server_address[1]}/v1", flush=True)
server.serve_forever()
