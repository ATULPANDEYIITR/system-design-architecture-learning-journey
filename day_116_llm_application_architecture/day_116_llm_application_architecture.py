"""Day 116 - LLM Application Architecture: token budgets, cache and bounded fallback."""
from dataclasses import dataclass

@dataclass(frozen=True)
class Request:
    tenant: str
    prompt: str
    estimated_tokens: int

CACHE = {}
TOKEN_BUDGET = 4000

def cache_key(request):
    # Tenant is part of the key to prevent cross-tenant response leakage.
    return (request.tenant, request.prompt.strip().lower())

def run_model(model, prompt):
    if model == "primary":
        raise TimeoutError("primary provider timed out")
    return f"{model} response to: {prompt[:40]}"

def handle(request):
    if not request.prompt.strip():
        return {"status":"REJECTED","reason":"empty prompt"}
    if request.estimated_tokens > TOKEN_BUDGET:
        return {"status":"REJECTED","reason":"token budget exceeded"}
    key = cache_key(request)
    if key in CACHE:
        return {"status":"CACHE_HIT","model":"cache","answer":CACHE[key]}
    errors = []
    for model in ("primary","fallback"):
        try:
            answer = run_model(model, request.prompt)
            CACHE[key] = answer
            return {"status":"OK","model":model,"answer":answer,"attempts":len(errors)+1}
        except TimeoutError as exc:
            errors.append(str(exc))
    return {"status":"UNAVAILABLE","errors":errors}

if __name__ == "__main__":
    requests = [Request("tenant-A","Explain idempotency",900),
                Request("tenant-A","Explain idempotency",900),
                Request("tenant-B","Explain idempotency",900),
                Request("tenant-A","long prompt",9000)]
    for request in requests:
        print(handle(request))
    print("Provider fallback is bounded; output safety and tenant quotas remain mandatory.")
