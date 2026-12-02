-- Wild Cards of Azeroth: the GM Menu's window (/wc gm, the Esc menu's GM Menu
-- button, or the minimap button's right click), for the host and co-hosts.
-- Its tabs come from WCGMMenu.lua.
--
-- Until 0.6 this was the lobby window, with Host and Join tabs. Now everyone
-- plays on the server, and the game's own login screen logs in there (the
-- client's lobby hooks, crates/wildcards/src/lobby.rs).

local UI = WC.UI

local window = UI.Window("WildCardsLobbyFrame", 760, 560, "Wild Cards GM Menu")
local tabs = UI.Tabs(window)
WC.LobbyWindow, WC.LobbyTabs = window, tabs

window:SetScript("OnShow", function()
    PlaySound("igCharacterInfoOpen")
end)

-- Opens the window, on a tab if one is given.
function WC.ShowLobby(tab)
    window:Show()
    if tab then
        tabs:Select(tab)
    end
end

-- /wc lobby and the minimap button's right click: the GM Menu (it tells players
-- who aren't the host or a co-host that it's theirs).
function WC.ToggleLobby()
    if WC.ToggleGMMenu then
        WC.ToggleGMMenu()
    end
end
