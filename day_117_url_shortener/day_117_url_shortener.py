"""Day 117 - URL Shortener: reversible Base62 keys and redirect lookup."""
ALPHABET = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
BASE = len(ALPHABET)

def encode_id(value: int) -> str:
    if value < 0:
        raise ValueError("identifier must be non-negative")
    if value == 0:
        return ALPHABET[0]
    chars = []
    while value:
        value, remainder = divmod(value, BASE)
        chars.append(ALPHABET[remainder])
    return "".join(reversed(chars))

def decode_key(key: str) -> int:
    if not key:
        raise ValueError("short code cannot be empty")
    value = 0
    for char in key:
        if char not in ALPHABET:
            raise ValueError("invalid Base62 character")
        value = value * BASE + ALPHABET.index(char)
    return value

if __name__ == "__main__":
    for identifier in (1, 62, 125, 987654):
        code = encode_id(identifier)
        print(identifier, "->", code, "->", decode_key(code))
    print("Production must enforce unique keys and validate redirect destinations.")
