package.path = "./?.lua;" .. package.path
ROOT = ROOT or "."
include = include or function(path) return dofile(ROOT .. "/lua/" .. path) end

local passed, failed = 0, 0
function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end

function eq(actual, expected, label)
	if actual ~= expected then
		error((label or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
	end
end

for _, f in ipairs(arg) do dofile(f) end

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
