return {
	groupName = "FluteGModConnect over the engine's HTTP",
	cases = {
		{
			name = "sync against the mock site, commands acked",
			async = true,
			timeout = 60,
			func = function()
				Flute.config.url = "http://host.docker.internal:18932"
				Flute.config.token = "flute_srv_" .. string.rep("0123456789abcdef", 3)
				Flute.config.allow_raw = true
				Flute.config.allow_insecure_http = true
				Flute.sync.run(function(ok, err)
					if not ok then return fail("first sync: " .. tostring(err)) end
					print("[flute-it] first sync ok, verified=" .. tostring(Flute.http.verified))
					timer.Simple(15, function()
						print("[flute-it] acks left=" .. #Flute.state.acks .. " journal1=" .. tostring(Flute.state.journal["1"]) .. " lastError=" .. tostring(Flute.sync.lastError))
						if #Flute.state.acks == 0 and Flute.state.journal["1"] and Flute.http.verified then
							done()
						else
							fail("acks were not delivered")
						end
					end)
				end)
			end,
		},
	},
}
