--!nonstrict
local inactive = {
    offline = "Mihomo 未连接 · 点击查看服务状态或启动代理",
    disabled = "Mihomo · TUN 未开启",
    direct = "直连模式",
    bypass = "当前策略未使用代理节点",
}

local function render(status)
    if type(status) ~= "table" or status.state ~= "active" then
        barWidget.render(ui.row({ align = "center", paddingH = 4 }, {
            ui.glyph({ name = "cat", size = 16, color = "on_surface" }),
        }))
        barWidget.setTooltip(inactive[type(status) == "table" and status.state] or "Mihomo · 点击管理代理服务")
        return
    end

    local delay = tonumber(status.delay)
    local latency = not delay and "--ms" or (delay == 0 and "超时" or `{delay}ms`)
    local mode = status.mode == "global" and "全局" or "规则 · 主策略"
    local via = status.tun and "TUN" or "系统代理"
    barWidget.render(ui.row({ gap = 6, align = "center", paddingH = 6 }, {
        ui.glyph({ name = "shield-check", size = 16, color = "primary" }),
        ui.label({ text = status.label, color = "on_surface", maxWidth = 150, maxLines = 1 }),
        ui.label({ text = latency, color = delay == 0 and "error" or "primary", maxLines = 1 }),
    }))
    barWidget.setTooltip(`Mihomo · {via} · {mode}\n{status.node} · {latency}`)
end

function onClick()
    noctalia.togglePanel("baizhu/mihomo:panel")
end

noctalia.state.watch("status", render)
render(noctalia.state.get("status"))
