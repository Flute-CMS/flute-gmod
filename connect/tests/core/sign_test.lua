local sha = include("flute/core/sha256.lua")
local sign = include("flute/core/sign.lua")

test("sha256 FIPS vectors", function()
	eq(sha.hex(""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "empty")
	eq(sha.hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "abc")
	eq(sha.hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
		"248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1", "448 bits")
	eq(sha.hex(string.rep("a", 1000)), "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3", "1000 a")
	eq(sha.hex("\0"), "6e340b9cffb37a989ca544e6bb780a2c78901d3fb33738768511a30617afa01d", "zero byte")
end)

test("sha256 block boundaries", function()
	eq(sha.hex(string.rep("a", 55)), "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318", "55")
	eq(sha.hex(string.rep("a", 56)), "b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a", "56")
	eq(sha.hex(string.rep("a", 64)), "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb", "64")
end)

test("hmac-sha256 RFC 4231", function()
	eq(sha.hmacHex(string.rep("\11", 20), "Hi There"),
		"b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7", "case 1")
	eq(sha.hmacHex("Jefe", "what do ya want for nothing?"),
		"5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843", "case 2")
	eq(sha.hmacHex(string.rep("\170", 131), "Test Using Larger Than Block-Size Key - Hash Key First"),
		"60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54", "case 6")
end)

local TOKEN = "flute_srv_000000000000000000000000000000000000000000000000"

test("request signature vector", function()
	local key = sign.key(TOKEN)
	eq(key, "cbe3cc46f0b79ea16de4264ea3ab137794211a5c110fe019f61da62e1bc91e6c", "K")
	eq(sign.sha256("{}"), "44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a", "bodyHash")
	eq(sign.keyId(key), "198d655d2b718c74ee009a316dccfb17", "key id")
	eq(sign.request(key, "1790000000000", "post", "/api/v1/link/sync", "{}", "0123456789abcdef0123456789abcdef"),
		"sha256=509dbb33cb45c3632c295cbc3d9aed2784d5184729aa4210a11be4aa8aa88a29", "signature")
end)

test("signed answer vector", function()
	local key = sign.key(TOKEN)
	local signed = '{"ok":true,"data":{}}'
	eq(sign.sha256(signed), "4abf9b7abadb46bb07b55d2551254999420515d76e9d5f6542407e892f731d60", "hash")
	local expected = "sha256=62e84f9e7f19ab2ae80abdd78c0f2841f5f5571eedec5f5091028e4b16a20edd"
	eq(sign.response(key, "0123456789abcdef0123456789abcdef", 200, signed), expected, "signature")
	eq(sign.verifyResponse(key, "0123456789abcdef0123456789abcdef", 200, signed, expected), true, "verify")
	eq(sign.verifyResponse(key, "0123456789abcdef0123456789abcdef", 401, signed, expected), false, "other status")
	eq(sign.verifyResponse(key, "0123456789abcdef0123456789abcdef", 200, signed .. " ", expected), false, "other body")
end)
