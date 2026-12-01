local json, sign, clock = Flute.json, Flute.core.sign, Flute.core.clock

local M = { lastTimestamp = 0, verified = nil }

local function header(headers, name)
	name = name:lower()
	for k, v in pairs(headers or {}) do
		if tostring(k):lower() == name then return v end
	end
	return nil
end

function M.encode(s)
	return (tostring(s):gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local function basePath(url)
	return url:match("^https?://[^/]+(/.*)$") or ""
end

local function timestamp()
	local ms = os.time() * 1000 + math.floor((SysTime() % 1) * 1000)
	if ms <= M.lastTimestamp then ms = M.lastTimestamp + 1 end
	M.lastTimestamp = ms
	return clock.formatMillis(ms)
end

function M.randomId()
	local seed = Flute.state.seq .. ":" .. SysTime() .. ":" .. os.time() .. ":" .. math.random() .. ":" .. GetHostName()
	Flute.state.seq = Flute.state.seq + 1
	Flute.store.save()
	return sign.sha256(seed):sub(1, 32)
end

local function readEnvelope(raw, code)
	local env = json.decode(raw)
	if type(env) ~= "table" then
		return { ok = false, status = code, failure = "http_" .. code }
	end
	local result = { ok = code >= 200 and code < 300, status = code, data = env.data }
	local err = type(env.errors) == "table" and env.errors[1]
	if type(err) == "table" then
		result.ok = false
		result.code = err.code
		result.message = err.message
		result.details = err.details
	end
	if not result.ok and not result.code then result.failure = "http_" .. code end
	return result
end

local function answer(code, body, headers, nonce, key)
	local outer = json.decode(body or "")
	if type(outer) ~= "table" or type(outer.signed) ~= "string" or type(outer.signature) ~= "string" then
		if code == 401 then return { ok = false, status = 401, failure = "token_rejected" } end
		M.verified = false
		return { ok = false, status = code, failure = "unsigned" }
	end
	if not sign.verifyResponse(key, nonce, code, outer.signed, outer.signature) then
		M.verified = false
		return { ok = false, status = code, failure = "bad_signature" }
	end
	M.verified = true
	local result = readEnvelope(outer.signed, code)
	result.retryAfter = tonumber(header(headers, "Retry-After"))
	return result
end

-- opts: method, path (after /api/v1/link, with query), body (table)
function M.request(opts, callback)
	local cfg = Flute.config
	if not Flute.settings.configured() then
		return callback({ ok = false, status = 0, failure = "not_configured", message = Flute.settings.problem() })
	end
	local attempt = opts.attempt or 1
	local method = opts.method or "GET"
	local body = method ~= "GET" and json.encode(opts.body or {}) or ""
	local target = basePath(cfg.url) .. "/api/v1/link" .. opts.path
	local key = sign.key(cfg.token)
	local headers = {
		["Accept"] = "application/json",
		["User-Agent"] = "FluteGModConnect/" .. Flute.VERSION,
	}
	for k, v in pairs(opts.headers or {}) do headers[k] = v end
	-- Nobody has confirmed the engine's HTTP checks the site's certificate on every branch, so the token never
	-- leaves the server: the key id names it, the signature over the nonce proves it, and only a signed answer counts.
	local nonce, ts = M.randomId(), timestamp()
	headers["X-Flute-Key"] = sign.keyId(key)
	headers["X-Flute-Nonce"] = nonce
	headers["X-Flute-Timestamp"] = ts
	headers["X-Flute-Signature"] = sign.request(key, ts, method, target, body, nonce)
	if cfg.debug then Flute.log(method .. " " .. target) end

	local started = HTTP({
		url = cfg.url:match("^(https?://[^/]+)") .. target,
		method = method,
		headers = headers,
		body = method ~= "GET" and body or nil,
		type = "application/json",
		timeout = cfg.http_timeout,
		success = function(code, responseBody, responseHeaders)
			if code == 503 and header(responseHeaders, "X-Flute-Restarting") == "1" then
				if attempt < 3 then
					local again = {}
					for k, v in pairs(opts) do again[k] = v end
					again.attempt = attempt + 1
					timer.Simple(tonumber(header(responseHeaders, "Retry-After")) or 1, function() M.request(again, callback) end)
					return
				end
				callback({ ok = false, status = 503, failure = "restarting" })
				return
			end
			local result = answer(code, responseBody, responseHeaders, nonce, key)
			if cfg.debug then Flute.log(method .. " " .. target .. " -> " .. code .. " " .. tostring(result.code or result.failure or "ok")) end
			callback(result)
		end,
		failed = function(reason)
			callback({ ok = false, status = 0, failure = "network", message = tostring(reason) })
		end,
	})
	if started == false then
		callback({ ok = false, status = 0, failure = "network", message = "HTTP is disabled (-disablehttp)" })
	end
end

function M.describe(result)
	if result.ok then return "ok" end
	if result.failure == "not_configured" then return result.message end
	if result.failure == "token_rejected" or result.code == "unauthorized" then
		return "the site did not accept the key: copy the token again from Admin → Servers → server → GameLink and run flute_setup"
	end
	if result.code == "invalid_signature" then
		return "the site refused the signature: check the server clock (±60 s)"
	end
	if result.failure == "unsigned" then
		return "the site did not sign its answer: nothing from it was run"
	end
	if result.failure == "bad_signature" then
		return "the answer's signature is wrong: somebody may be answering instead of the site"
	end
	if result.failure == "network" then return "network error: " .. tostring(result.message) end
	if result.code then return result.status .. " " .. result.code .. (result.message and (": " .. result.message) or "") end
	return tostring(result.failure or result.status)
end

return M
