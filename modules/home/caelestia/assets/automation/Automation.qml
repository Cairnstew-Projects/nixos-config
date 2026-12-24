pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Caelestia
import Caelestia.Config
import qs.services
import qs.utils

Singleton {
    id: root

    property var tabsOrder: []
    property var pluginsMap: ({})
    property var controlsMap: ({})
    readonly property var drawers: ["bar", "osd", "session", "launcher", "dashboard", "utilities", "sidebar"]

    function init(): void {}

    function _json(value: var): string {
        try {
            return JSON.stringify(value);
        } catch (e) {
            return JSON.stringify({ ok: false, error: String(e) });
        }
    }

    function _safe(fn: var, fallback: var): var {
        try {
            const v = fn();
            return v === undefined ? fallback : v;
        } catch (e) {
            return fallback;
        }
    }

    function _stateFor(screen: var): var {
        const st = ShellState.forScreen(screen);
        if (!st)
            return null;
        return {
            screen: screen ? screen.name : "?",
            bar: st.bar,
            osd: st.osd,
            session: st.session,
            launcher: st.launcher,
            dashboard: st.dashboard,
            utilities: st.utilities,
            sidebar: st.sidebar,
            dashboardTab: st.dashboardTab
        };
    }

    function uiState(): string {
        const screens = [];
        for (const s of Quickshell.screens) {
            const state = _stateFor(s);
            if (state)
                screens.push(state);
        }
        const activeState = ShellState.forActive();
        return _json({
            screens: screens,
            active: activeState ? _stateFor(activeState.modelData) : null,
            focusedMonitor: _safe(() => Hypr.focusedMonitor ? Hypr.focusedMonitor.name : null, null)
        });
    }

    function setDrawer(drawer: string, open: bool): string {
        const st = ShellState.forActive();
        if (!st || drawers.indexOf(drawer) < 0)
            return _json({ ok: false, error: "unknown drawer or no active screen", drawer: drawer });
        st[drawer] = open;
        return _json({ ok: true, drawer: drawer, open: st[drawer] });
    }

    function registerTab(text: string): void {
        if (tabsOrder.indexOf(text) < 0)
            tabsOrder = tabsOrder.concat([text]);
    }

    function _tabList(): var {
        return tabsOrder.map((text, i) => ({ index: i, text: text }));
    }

    function tabs(): string {
        return _json(_tabList());
    }

    function selectTab(target: string): string {
        const list = _tabList();
        const raw = String(target);
        const asNum = Number(raw);
        let match = raw !== "" && !isNaN(asNum) ? list.find(t => t.index === asNum) : null;
        if (!match) {
            const needle = raw.toLowerCase();
            match = list.find(t => String(t.text).toLowerCase() === needle) || null;
        }
        if (!match) {
            const needle = raw.toLowerCase();
            match = list.find(t => String(t.text).toLowerCase().indexOf(needle) >= 0) || null;
        }
        const st = ShellState.forActive();
        if (!st || !match)
            return _json({ ok: false, error: "tab not found", target: target, tabs: list });
        st.dashboardTab = match.index;
        return _json({ ok: true, index: match.index, text: match.text, tabs: list });
    }

    // Custom-UI plugin convention: Automation.register(id, { title, state, actions })
    function register(id: string, spec: var): void {
        pluginsMap[id] = spec;
    }

    function plugins(): string {
        return _json(Object.keys(pluginsMap).map(id => ({
            id: id,
            title: pluginsMap[id] && pluginsMap[id].title ? pluginsMap[id].title : id
        })));
    }

    function pluginState(id: string): string {
        const p = pluginsMap[id];
        if (!p)
            return _json({ ok: false, error: "unknown plugin", id: id });
        try {
            const state = typeof p.state === "function" ? p.state() : p.state;
            return _json({ ok: true, id: id, state: state });
        } catch (e) {
            return _json({ ok: false, error: String(e) });
        }
    }

    function pluginAction(id: string, name: string, argsJson: string): string {
        const p = pluginsMap[id];
        if (!p || !p.actions || typeof p.actions[name] !== "function")
            return _json({ ok: false, error: "unknown plugin action", id: id, action: name });
        try {
            let args = null;
            try {
                args = argsJson ? JSON.parse(argsJson) : null;
            } catch (e) {
                args = null;
            }
            const result = p.actions[name](args);
            return _json({ ok: true, id: id, action: name, result: result === undefined ? null : result });
        } catch (e) {
            return _json({ ok: false, error: String(e) });
        }
    }

    // UI control registry: Automation.registerControl(id, { label, group, invoke })
    function registerControl(id: string, spec: var): void {
        controlsMap[id] = spec;
    }

    function controls(): string {
        return _json(Object.keys(controlsMap).map(id => ({
            id: id,
            label: controlsMap[id] && controlsMap[id].label ? controlsMap[id].label : id,
            group: controlsMap[id] && controlsMap[id].group ? controlsMap[id].group : ""
        })));
    }

    function invokeControl(id: string): string {
        const c = controlsMap[id];
        if (!c || typeof c.invoke !== "function")
            return _json({ ok: false, error: "unknown control", id: id });
        try {
            const result = c.invoke();
            return _json({ ok: true, id: id, result: result === undefined ? null : result });
        } catch (e) {
            return _json({ ok: false, error: String(e) });
        }
    }

    function services(): string {
        return _json({
            audio: _safe(() => ({
                volume: Audio.volume,
                muted: Audio.muted,
                sink: Audio.sink ? Audio.sink.name : null,
                source: Audio.source ? Audio.source.name : null,
                sinks: (Audio.sinks || []).map(s => ({ name: s.name, description: s.description, volume: s.audio ? s.audio.volume : null, muted: s.audio ? s.audio.muted : null })),
                sources: (Audio.sources || []).map(s => ({ name: s.name, description: s.description })),
                streamCount: (Audio.streams || []).length
            }), null),
            brightness: _safe(() => (Brightness.monitors || []).map(m => ({ screen: m.modelData ? m.modelData.name : null, brightness: m["brightness"] })), []),
            network: _safe(() => ({
                wifiEnabled: Nmcli.wifiEnabled,
                connected: Nmcli.isConnected,
                interface: Nmcli.activeInterface,
                connection: Nmcli.activeConnection,
                scanning: Nmcli.scanning,
                savedConnections: (Nmcli.savedConnections || []).length,
                activeSsid: Nmcli.active ? Nmcli.active["ssid"] : null,
                networks: (Nmcli.networks || []).slice(0, 30).map(n => ({ ssid: n["ssid"], signal: n["strength"], security: n["security"], active: n["active"] }))
            }), null),
            vpn: _safe(() => ({ connected: VPN.connected, connecting: VPN.connecting, disconnecting: VPN.disconnecting, provider: VPN.providerName, server: VPN.serverLocation }), null),
            bluetooth: _safe(() => ({ enabled: Bluetooth.defaultAdapter ? Bluetooth.defaultAdapter["enabled"] : false, devices: (Bluetooth.devices && Bluetooth.devices.values ? Bluetooth.devices.values : []).map(d => ({ name: d.name, connected: d.connected, bonded: d.bonded })) }), null),
            weather: _safe(() => ({ city: Weather.city, temp: Weather.temp, description: Weather.description, humidity: Weather.humidity, windSpeed: Weather.windSpeed }), null),
            screens: Quickshell.screens.map(s => ({ name: s.name, width: s.width, height: s.height, scale: s.scale }))
        });
    }

    function serviceAction(domain: string, action: string, argsJson: string): string {
        try {
            let args = {};
            try {
                args = argsJson ? JSON.parse(argsJson) : {};
            } catch (e) {
                args = {};
            }
            if (domain === "audio" && action === "setVolume") {
                const v = Number(args.value);
                if (isNaN(v))
                    return _json({ ok: false, error: "value must be a number" });
                Audio.setVolume(v);
                return _json({ ok: true, domain: domain, action: action, volume: Audio.volume });
            }
            if (domain === "audio" && action === "cycleOutput") {
                Audio.cycleNextAudioOutput();
                return _json({ ok: true, domain: domain, action: action });
            }
            if (domain === "gameMode") {
                if (action === "enable")
                    GameMode.enabled = true;
                else if (action === "disable")
                    GameMode.enabled = false;
                else if (action === "toggle")
                    GameMode.enabled = !GameMode.enabled;
                else
                    return _json({ ok: false, error: "unsupported gameMode action", action: action });
                return _json({ ok: true, domain: domain, action: action, enabled: GameMode.enabled });
            }
            if (domain === "idleInhibitor") {
                if (action === "enable")
                    IdleInhibitor.enabled = true;
                else if (action === "disable")
                    IdleInhibitor.enabled = false;
                else if (action === "toggle")
                    IdleInhibitor.enabled = !IdleInhibitor.enabled;
                else
                    return _json({ ok: false, error: "unsupported idleInhibitor action", action: action });
                return _json({ ok: true, domain: domain, action: action, enabled: IdleInhibitor.enabled });
            }
            if (domain === "vpn" && action === "toggle" && typeof VPN.toggle === "function") {
                VPN.toggle();
                return _json({ ok: true, domain: domain, action: action, connected: VPN.connected });
            }
            return _json({ ok: false, error: "unsupported service action", domain: domain, action: action });
        } catch (e) {
            return _json({ ok: false, error: String(e) });
        }
    }

    IpcHandler {
        target: "automation"

        function uiState(): string { return root.uiState(); }
        function setDrawer(drawer: string, open: bool): string { return root.setDrawer(drawer, open); }
        function tabs(): string { return root.tabs(); }
        function selectTab(tabName: string): string { return root.selectTab(tabName); }
        function plugins(): string { return root.plugins(); }
        function pluginState(pluginId: string): string { return root.pluginState(pluginId); }
        function pluginAction(pluginId: string, actionName: string, argsJson: string): string { return root.pluginAction(pluginId, actionName, argsJson); }
        function controls(): string { return root.controls(); }
        function invokeControl(controlId: string): string { return root.invokeControl(controlId); }
        function services(): string { return root.services(); }
        function serviceAction(domain: string, actionName: string, argsJson: string): string { return root.serviceAction(domain, actionName, argsJson); }
    }
}
