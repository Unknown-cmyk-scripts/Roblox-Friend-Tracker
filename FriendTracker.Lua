--[[
    Friend Activity Tracker

    Displays only friends returned as online by Roblox.

    Statuses:
      Online
      Online In Website
      Playing: [game name]

    The main online-friends list displays DisplayName.
    Usernames remain internal for exact matching and watchlist functions.
]]

--// Services
local Players = game:GetService("Players")
local SocialService = game:GetService("SocialService")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer

--// Load Rayfield
local Rayfield

local loaded, loadError = pcall(function()
    Rayfield = loadstring(game:HttpGet("https://sirius.menu/rayfield"))()
end)

if not loaded or not Rayfield then
    warn("Friend Activity Tracker: Could not load Rayfield:", loadError)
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

--// State
local onlineFriends = {}
local onlineByUsername = {}
local onlineByUserId = {}
local trackedTargets = {}

local trackerEnabled = false
local remindersEnabled = false

local reminderDelay = 300
local lastReminder = os.clock()

local MAX_WATCHLIST = 10
local REFRESH_INTERVAL = 30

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

--// Determine status
local function getFriendStatus(friend)
    -- Roblox identifies LocationType 0 as the mobile website.
    if friend.LocationType == 0 then
        return "Online In Website"
    end

    -- A PlaceId indicates a game/place location.
    if friend.PlaceId then
        local gameName = tostring(friend.LastLocation or "")

        if gameName ~= "" then
            return "Playing: " .. gameName
        end

        return "Playing: Place ID " .. tostring(friend.PlaceId)
    end

    return "Online"
end

--// Find a friend by exact username or numeric UserId
local function findOnlineFriend(query)
    query = tostring(query or "")
    query = query:gsub("^%s+", ""):gsub("%s+$", "")

    if query == "" then
        return nil
    end

    local usernameKey = string.lower(query)
    local byUsername = onlineByUsername[usernameKey]

    if byUsername then
        return byUsername
    end

    local numericId = tonumber(query)

    if numericId then
        return onlineByUserId[numericId]
    end

    return nil
end

--// Watchlist checking
local function updateWatchlist()
    for usernameKey, target in pairs(trackedTargets) do
        local friend = onlineByUsername[usernameKey]

        if friend then
            target.missingChecks = 0

            if target.wasOnline == false then
                notify(
                    "Friend appeared online",
                    friend.DisplayName .. " appeared in your online-friends results."
                )
            end

            target.wasOnline = true
        else
            if target.wasOnline == true then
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
end

--// Fetch online friends only
local function updateFriendList()
    local success, result = pcall(function()
        return LocalPlayer:GetFriendsOnlineAsync(200)
    end)

    if not success then
        warn("Friend Activity Tracker: Online-friends refresh failed:", result)
        return false
    end

    local updatedFriends = {}
    local updatedByUsername = {}
    local updatedByUserId = {}

    for _, friend in ipairs(result) do
        -- Only include friends Roblox explicitly reports as online.
        if type(friend) == "table"
            and friend.IsOnline == true
            and friend.VisitorId
            and friend.UserName then

            local userId = tonumber(friend.VisitorId)
            local username = tostring(friend.UserName)
            local displayName = tostring(friend.DisplayName or username)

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
        return string.lower(a.DisplayName) < string.lower(b.DisplayName)
    end)

    -- Replace previous results only after a successful request.
    onlineFriends = updatedFriends
    onlineByUsername = updatedByUsername
    onlineByUserId = updatedByUserId

    updateWatchlist()

    return true
end

--// Paragraph updater
local function updateParagraph(tab, paragraph, title, content)
    if paragraph then
        local success = pcall(function()
            paragraph:Set({
                Title = title,
                Content = content
            })
        end)

        if success then
            return paragraph
        end
    end

    return tab:CreateParagraph({
        Title = title,
        Content = content
    })
end

--// Main display
local onlineParagraph = MainTab:CreateParagraph({
    Title = "Online Friends",
    Content = "Press Refresh to check your visible online friends."
})

local countParagraph = MainTab:CreateParagraph({
    Title = "Online Count",
    Content = "0 visible online friends"
})

local function renderOnlineFriends()
    local lines = {}

    for _, friend in ipairs(onlineFriends) do
        -- DisplayName is shown here, not Username.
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

    onlineParagraph = updateParagraph(
        MainTab,
        onlineParagraph,
        "Online Friends",
        content
    )

    countParagraph = updateParagraph(
        MainTab,
        countParagraph,
        "Online Count",
        tostring(#onlineFriends) .. " visible online friends"
    )
end

--// Watchlist display
local watchlistParagraph = WatchlistTab:CreateParagraph({
    Title = "Watchlist",
    Content = "No usernames added."
})

local function renderWatchlist()
    local names = {}

    for _, target in pairs(trackedTargets) do
        local friend = onlineByUsername[string.lower(target.username)]

        local displayName = friend and friend.DisplayName or target.username

        local status = target.wasOnline
            and "Currently visible online"
            or "Not currently in online results"

        table.insert(
            names,
            displayName .. " — " .. status
        )
    end

    table.sort(names)

    local content

    if #names == 0 then
        content = "No usernames added."
    else
        content = table.concat(names, "\n")
    end

    watchlistParagraph = updateParagraph(
        WatchlistTab,
        watchlistParagraph,
        "Watchlist",
        content
    )
end

--// Refresh
local function refresh()
    local success = updateFriendList()

    if success then
        renderOnlineFriends()
        renderWatchlist()

        notify(
            "Refresh complete",
            tostring(#onlineFriends) .. " visible online friends found."
        )
    else
        notify(
            "Refresh failed",
            "Roblox did not return online-friends data. Previous results were kept."
        )
    end
end

--// Main tab controls
MainTab:CreateButton({
    Name = "Refresh Online Friends",
    Callback = function()
        refresh()
    end
})

MainTab:CreateToggle({
    Name = "Enable Tracker",
    CurrentValue = false,
    Flag = "FriendTrackerEnabled",
    Callback = function(value)
        trackerEnabled = value

        if trackerEnabled then
            notify(
                "Tracker enabled",
                "Checking visible online friends every 30 seconds."
            )

            task.spawn(function()
                while trackerEnabled do
                    refresh()
                    task.wait(REFRESH_INTERVAL)
                end
            end)
        else
            notify(
                "Tracker disabled",
                "Automatic refreshing is off."
            )
        end
    end
})

--// Watchlist tab controls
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
            notify("Already added", username .. " is already on your watchlist.")
            return
        end

        local total = 0

        for _ in pairs(trackedTargets) do
            total = total + 1
        end

        if total >= MAX_WATCHLIST then
            notify("Watchlist full", "You can watch up to 10 usernames.")
            return
        end

        local currentlyOnline = onlineByUsername[key] ~= nil

        trackedTargets[key] = {
            username = username,
            wasOnline = currentlyOnline,
            missingChecks = 0
        }

        renderWatchlist()

        notify(
            "Added to watchlist",
            username .. " will be checked against your visible online-friends results."
        )
    end
})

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

            notify("Removed", "Username removed from your watchlist.")
        else
            notify("Not found", "That username is not on your watchlist.")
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

SettingsTab:CreateToggle({
    Name = "Enable Reminders",
    CurrentValue = false,
    Flag = "FriendTrackerReminders",
    Callback = function(value)
        remindersEnabled = value
        lastReminder = os.clock()

        notify(
            "Reminders",
            remindersEnabled and "Reminders enabled." or "Reminders disabled."
        )
    end
})

--// Settings: search by username or UserId
local searchInput = ""

SettingsTab:CreateInput({
    Name = "Search Online Friend",
    PlaceholderText = "Username or numeric UserID",
    RemoveTextAfterFocusLost = false,
    Callback = function(text)
        searchInput = text
    end
})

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

--// Settings: Roblox invite prompt
SettingsTab:CreateButton({
    Name = "Open Roblox Invite Prompt",
    Callback = function()
        local success, canInvite = pcall(function()
            return SocialService:CanSendGameInviteAsync(LocalPlayer)
        end)

        if not success or not canInvite then
            notify(
                "Invite unavailable",
                "Roblox did not allow an invite prompt here."
            )
            return
        end

        local inviteSuccess, inviteError = pcall(function()
            local options = Instance.new("ExperienceInviteOptions")
            SocialService:PromptGameInvite(LocalPlayer, options)
        end)

        if not inviteSuccess then
            warn("Invite prompt failed:", inviteError)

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

--// Scrollbar support
local function enableScrolling()
    local roots = {}

    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")

    if playerGui then
        table.insert(roots, playerGui)
    end

    pcall(function()
        table.insert(roots, CoreGui)
    end)

    for _, root in ipairs(roots) do
        for _, object in ipairs(root:GetDescendants()) do
            if object:IsA("ScrollingFrame") then
                local hasVerticalLayout = false

                for _, child in ipairs(object:GetDescendants()) do
                    if child:IsA("UIListLayout")
                        and child.FillDirection == Enum.FillDirection.Vertical then

                        hasVerticalLayout = true
                        break
                    end
                end

                if hasVerticalLayout then
                    pcall(function()
                        object.Active = true
                        object.ScrollingEnabled = true
                        object.ScrollingDirection = Enum.ScrollingDirection.Y
                        object.AutomaticCanvasSize = Enum.AutomaticSize.Y
                        object.ScrollBarThickness = 8
                        object.ScrollBarImageTransparency = 0
                        object.ScrollBarImageColor3 =
                            Color3.fromRGB(120, 140, 255)
                        object.VerticalScrollBarInset =
                            Enum.ScrollBarInset.ScrollBar
                    end)
                end
            end
        end
    end
end

task.spawn(function()
    for _ = 1, 20 do
        enableScrolling()
        task.wait(0.5)
    end
end)

--// Initial refresh
task.spawn(function()
    task.wait(1)
    refresh()
end)

print("Friend Activity Tracker loaded.")
