
--[[
    Friend Activity Tracker

    Displays only friends Roblox returns as online.

    Main list:
      DisplayName — Online
      DisplayName — Online In Website
      DisplayName — Playing: [game name]

    Usernames are used internally for exact matching.
]]

--// Services
local Players = game:GetService("Players")
local SocialService = game:GetService("SocialService")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer

--// Load Rayfield
local Rayfield

local loaded, loadError = pcall(function()
    Rayfield = loadstring(
        game:HttpGet("https://sirius.menu/rayfield")
    )()
end)

if not loaded or not Rayfield then
    warn("Friend Activity Tracker: Rayfield failed to load:", loadError)
    return
end

--// Window
local Window = Rayfield:CreateWindow({
    Name = "Friend Activity Tracker",
    LoadingTitle = "Friend Activity Tracker",
    LoadingSubtitle = "Online friends only",
    ConfigurationSaving = {
        Enabled = false
    },
    Discord = {
        Enabled = false
    },
    KeySystem = false
})

--// Tabs
local MainTab = Window:CreateTab("Main", 4483362458)
local WatchlistTab = Window:CreateTab("Watchlist", 4483362458)
local SettingsTab = Window:CreateTab("Settings", 4483362458)

--// Configuration
local REFRESH_INTERVAL = 30
local MAX_WATCHLIST = 10

--// State
local onlineFriends = {}
local onlineByUsername = {}
local onlineByUserId = {}

local trackedTargets = {}

local trackerEnabled = false
local trackerRunId = 0

local remindersEnabled = false
local reminderDelay = 300
local lastReminder = os.clock()

local refreshing = false

--// Notifications
local function notify(title, content, duration)
    pcall(function()
        Rayfield:Notify({
            Title = title,
            Content = content,
            Duration = duration or 5
        })
    end)
end

--// Status classification
local function getFriendStatus(friend)
    local locationType = tonumber(friend.LocationType)

    -- Mobile website and desktop website
    if locationType == 0 or locationType == 2 then
        return "Online In Website"
    end

    -- Mobile game and desktop game
    if locationType == 1 or locationType == 4 then
        local gameName = tostring(friend.LastLocation or "")

        if gameName ~= "" then
            return "Playing: " .. gameName
        end

        if friend.PlaceId then
            return "Playing: Place ID " .. tostring(friend.PlaceId)
        end

        return "Playing"
    end

    -- Studio and Team Create are not classified as playing a game.
    -- Xbox app and unknown online locations use the general Online label.
    if locationType == 3 or locationType == 6 then
        return "Online"
    end

    if friend.PlaceId then
        local gameName = tostring(friend.LastLocation or "")

        if gameName ~= "" then
            return "Playing: " .. gameName
        end

        return "Playing: Place ID " .. tostring(friend.PlaceId)
    end

    return "Online"
end

--// Search current online results
local function findOnlineFriend(query)
    query = tostring(query or "")
    query = query:gsub("^%s+", ""):gsub("%s+$", "")

    if query == "" then
        return nil
    end

    local usernameKey = string.lower(query)
    local friend = onlineByUsername[usernameKey]

    if friend then
        return friend
    end

    local userId = tonumber(query)

    if userId then
        return onlineByUserId[userId]
    end

    return nil
end

--// Watchlist
local function updateWatchlist()
    for usernameKey, target in pairs(trackedTargets) do
        local friend = onlineByUsername[usernameKey]

        if friend then
            target.missingChecks = 0

            if target.wasOnline == false then
                notify(
                    "Friend appeared online",
                    friend.DisplayName ..
                        " appeared in your online-friends results."
                )
            end

            target.wasOnline = true

        elseif target.wasOnline == true then
            target.missingChecks = target.missingChecks + 1

            if target.missingChecks >= 2 then
                target.wasOnline = false
                target.missingChecks = 0
            end

        else
            target.wasOnline = false
        end
    end
end

--// Fetch online friends only
local function updateFriendList()
    local success, result = pcall(function()
        return LocalPlayer:GetFriendsOnlineAsync(200)
    end)

    if not success then
        warn("Friend Activity Tracker: Refresh failed:", result)
        return false
    end

    if type(result) ~= "table" then
        warn("Friend Activity Tracker: Roblox returned invalid friend data.")
        return false
    end

    local updatedFriends = {}
    local updatedByUsername = {}
    local updatedByUserId = {}

    for _, friend in ipairs(result) do
        if type(friend) == "table"
            and friend.IsOnline == true
            and friend.VisitorId
            and friend.UserName then

            local userId = tonumber(friend.VisitorId)
            local username = tostring(friend.UserName)
            local displayName = tostring(
                friend.DisplayName or username
            )

            if userId then
                local entry = {
                    UserId = userId,
                    Username = username,
                    DisplayName = displayName,
                    Status = getFriendStatus(friend)
                }

                table.insert(updatedFriends, entry)

                updatedByUsername[string.lower(username)] = entry
                updatedByUserId[userId] = entry
            end
        end
    end

    table.sort(updatedFriends, function(a, b)
        return string.lower(a.DisplayName) <
            string.lower(b.DisplayName)
    end)

    -- Replace cached results only after a successful response.
    onlineFriends = updatedFriends
    onlineByUsername = updatedByUsername
    onlineByUserId = updatedByUserId

    updateWatchlist()

    return true
end

--// Main list paragraph
local onlineParagraph = MainTab:CreateParagraph({
    Title = "Online Friends",
    Content = "Press Refresh to check your visible online friends."
})

local countParagraph = MainTab:CreateParagraph({
    Title = "Online Count",
    Content = "0 visible online friends"
})

--// Watchlist paragraph
local watchlistParagraph = WatchlistTab:CreateParagraph({
    Title = "Watchlist",
    Content = "No usernames added."
})

--// Paragraph updates
local function setParagraph(paragraph, title, content)
    local success, err = pcall(function()
        paragraph:Set({
            Title = title,
            Content = content
        })
    end)

    if not success then
        warn("Friend Activity Tracker: Paragraph update failed:", err)
    end
end

--// Render online friends
local function renderOnlineFriends()
    local lines = {}

    for _, friend in ipairs(onlineFriends) do
        table.insert(
            lines,
            friend.DisplayName .. " — " .. friend.Status
        )
    end

    local content

    if #lines == 0 then
        content = "No visible online friends were returned."
    else
        content = table.concat(lines, "\n")
    end

    setParagraph(
        onlineParagraph,
        "Online Friends",
        content
    )

    setParagraph(
        countParagraph,
        "Online Count",
        tostring(#onlineFriends) .. " visible online friends"
    )
end

--// Render watchlist
local function renderWatchlist()
    local lines = {}

    for usernameKey, target in pairs(trackedTargets) do
        local friend = onlineByUsername[usernameKey]

        local displayName = friend
            and friend.DisplayName
            or target.username

        local status = target.wasOnline
            and "Currently visible online"
            or "Not currently in online results"

        table.insert(
            lines,
            displayName .. " — " .. status
        )
    end

    table.sort(lines)

    local content

    if #lines == 0 then
        content = "No usernames added."
    else
        content = table.concat(lines, "\n")
    end

    setParagraph(
        watchlistParagraph,
        "Watchlist",
        content
    )
end

--// Refresh with overlap protection
local function refresh()
    if refreshing then
        return false
    end

    refreshing = true

    local success, result = pcall(updateFriendList)

    refreshing = false

    if not success or not result then
        notify(
            "Refresh failed",
            "Roblox did not return usable online-friends data."
        )
        return false
    end

    renderOnlineFriends()
    renderWatchlist()

    notify(
        "Refresh complete",
        tostring(#onlineFriends) .. " visible online friends found."
    )

    return true
end

--// Main tab: manual refresh
MainTab:CreateButton({
    Name = "Refresh Online Friends",
    Callback = function()
        refresh()
    end
})

--// Main tab: automatic tracker
MainTab:CreateToggle({
    Name = "Enable Tracker",
    CurrentValue = false,
    Flag = "FriendTrackerEnabled",

    Callback = function(value)
        trackerEnabled = value

        -- Invalidate any previous polling loop.
        trackerRunId = trackerRunId + 1

        local thisRun = trackerRunId

        if not value then
            notify(
                "Tracker disabled",
                "Automatic refreshing is off."
            )
            return
        end

        notify(
            "Tracker enabled",
            "Checking visible online friends every 30 seconds."
        )

        task.spawn(function()
            while trackerEnabled and trackerRunId == thisRun do
                refresh()
                task.wait(REFRESH_INTERVAL)
            end
        end)
    end
})

--// Watchlist: add username
local watchlistInput = ""

WatchlistTab:CreateInput({
    Name = "Username to Watch",
    PlaceholderText = "Enter exact Roblox username",
    RemoveTextAfterFocusLost = false,

    Callback = function(text)
        watchlistInput = text
    end
})

WatchlistTab:CreateButton({
    Name = "Add to Watchlist",

    Callback = function()
        local username = tostring(watchlistInput or "")
        username = username:gsub("^%s+", ""):gsub("%s+$", "")

        if username == "" then
            notify("Missing username", "Enter a username first.")
            return
        end

        if not username:match("^[%w_]+$")
            or #username < 3
            or #username > 20 then

            notify("Invalid username", "Enter a valid Roblox username.")
            return
        end

        local key = string.lower(username)

        if trackedTargets[key] then
            notify(
                "Already added",
                username .. " is already on your watchlist."
            )
            return
        end

        local total = 0

        for _ in pairs(trackedTargets) do
            total = total + 1
        end

        if total >= MAX_WATCHLIST then
            notify(
                "Watchlist full",
                "You can watch up to 10 usernames."
            )
            return
        end

        trackedTargets[key] = {
            username = username,
            wasOnline = onlineByUsername[key] ~= nil,
            missingChecks = 0
        }

        renderWatchlist()

        notify(
            "Added to watchlist",
            username .. " was added."
        )
    end
})

--// Watchlist: remove username
local removeInput = ""

WatchlistTab:CreateInput({
    Name = "Username to Remove",
    PlaceholderText = "Enter exact username",
    RemoveTextAfterFocusLost = false,

    Callback = function(text)
        removeInput = text
    end
})

WatchlistTab:CreateButton({
    Name = "Remove from Watchlist",

    Callback = function()
        local key = string.lower(tostring(removeInput or ""))
        key = key:gsub("^%s+", ""):gsub("%s+$", "")

        if trackedTargets[key] then
            trackedTargets[key] = nil
            renderWatchlist()

            notify(
                "Removed",
                "Username removed from your watchlist."
            )
        else
            notify(
                "Not found",
                "That username is not on your watchlist."
            )
        end
    end
})

--// Settings: reminder interval
SettingsTab:CreateDropdown({
    Name = "Reminder Interval",

    Options = {
        "5-minute reminder",
        "10-minute reminder"
    },

    CurrentOption = {
        "5-minute reminder"
    },

    MultipleOptions = false,
    Flag = "FriendTrackerReminderInterval",

    Callback = function(option)
        if type(option) == "table" then
            option = option[1]
        end

        if option == "10-minute reminder" then
            reminderDelay = 600
        else
            reminderDelay = 300
        end

        lastReminder = os.clock()
    end
})

--// Settings: reminders toggle
SettingsTab:CreateToggle({
    Name = "Enable Reminders",
    CurrentValue = false,
    Flag = "FriendTrackerReminders",

    Callback = function(value)
        remindersEnabled = value
        lastReminder = os.clock()

        notify(
            "Reminders",
            value and "Reminders enabled." or "Reminders disabled."
        )
    end
})

--// Settings: search input
local searchInput = ""

SettingsTab:CreateInput({
    Name = "Search Online Friend",
    PlaceholderText = "Username or numeric UserID",
    RemoveTextAfterFocusLost = false,

    Callback = function(text)
        searchInput = text
    end
})

--// Settings: check status
SettingsTab:CreateButton({
    Name = "Check Friend Status",

    Callback = function()
        local friend = findOnlineFriend(searchInput)

        if friend then
            notify(
                friend.DisplayName,
                friend.Status,
                7
            )
        else
            notify(
                "Not in online results",
                "No matching visible online friend was returned."
            )
        end
    end
})

--// Settings: invite searched friend
SettingsTab:CreateButton({
    Name = "Invite Searched Friend",

    Callback = function()
        local friend = findOnlineFriend(searchInput)

        if not friend then
            notify(
                "Friend not found",
                "Search for a currently visible online friend first."
            )
            return
        end

        local canCheck, canInvite = pcall(function()
            return SocialService:CanSendGameInviteAsync(
                LocalPlayer,
                friend.UserId
            )
        end)

        if not canCheck or not canInvite then
            notify(
                "Invite unavailable",
                "Roblox did not allow an invite to this friend."
            )
            return
        end

        local inviteSuccess, inviteError = pcall(function()
            local options = Instance.new("ExperienceInviteOptions")
            options.InviteUser = friend.UserId

            SocialService:PromptGameInvite(
                LocalPlayer,
                options
            )
        end)

        if not inviteSuccess then
            warn("Friend Activity Tracker invite error:", inviteError)

            notify(
                "Invite failed",
                "Roblox could not open the invite prompt."
            )
        end
    end
})

--// Reminder loop
task.spawn(function()
    while true do
        task.wait(1)

        if remindersEnabled
            and os.clock() - lastReminder >= reminderDelay then

            lastReminder = os.clock()

            notify(
                "Friend Activity Tracker",
                tostring(#onlineFriends) ..
                    " visible online friends in the latest results."
            )
        end
    end
end)

--// Scrollbar appearance
-- Do not override CanvasSize or AutomaticCanvasSize.
-- Rayfield should manage its own scrolling layout.
task.spawn(function()
    task.wait(2)

    for _, object in ipairs(CoreGui:GetDescendants()) do
        if object:IsA("ScrollingFrame") then
            pcall(function()
                object.ScrollBarThickness = 8
                object.ScrollBarImageTransparency = 0
                object.ScrollBarImageColor3 =
                    Color3.fromRGB(120, 140, 255)
            end)
        end
    end
end)

--// Initial refresh
task.spawn(function()
    task.wait(1)
    refresh()
end)

print("Friend Activity Tracker loaded.")
