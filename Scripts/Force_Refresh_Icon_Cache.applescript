-- Media Organizer: Force Refresh Icon Cache
-- Use this script in Script Editor if your Dock icon gets "stuck" in the wrong mode.

display dialog "This will restart your Dock to force an App Icon refresh. Continue?" buttons {"Cancel", "Refresh Dock"} default button "Refresh Dock"

set choice to button returned of result

if choice is "Refresh Dock" then
	do shell script "killall Dock"
	delay 1
	display notification "Dock has been refreshed." with title "Media Organizer" subtitle "Icon Cache Cleared"
end if
