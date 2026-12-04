
-- Friend Activity Tracker
-- Online friends, username watchlist, reminders and invites.

local Players = game:GetService("Players")
local SocialService = game:GetService("SocialService")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer

-- Load Rayfield
local Rayfield = loadstring(game:HttpGet(
    "https://sirius.menu/rayfield"
))()

local Window = Rayfield:CreateWindow({
    Name = "Friend Activity Tracker",
    LoadingTitle = "Friend Activity Tracker",
    LoadingSubtitle = "Online friend monitoring",
    ConfigurationSaving = {
        Enabled = false
    },
    KeySystem = false
})

-- Three tabs
local MainTab = Window:CreateTab("Main")
local WatchlistTab = Window:CreateTab("Watchlist")
local SettingsTab = Window:CreateTab("Settings")

-- State
local trackerEnabled = false
local reminderDelay = 300
local generation = 0

local onlineFriends = {}
local trackedFriends = {}
local trackedTargets = {}

local inviteQuery = ""
local statusQuery = ""
local targetQuery = ""

local MAX_TRACKED_TARGETS = 10

-- UI labels
local FriendList = MainTab:CreateParagraph({
    Title = "Online Friends",
    Content = "Press Refresh to load your online friends."
})

local TargetList = WatchlistTab:CreateParagraph({
    Title = "Tracked Friends (0/10)",
    Content = "No tracked users yet."
})

local StatusLabel = MainTab:CreateLabel("Tracker: OFF")

-- Notifications
local function notify(title, content)
    Rayfield:Notify({
        Title = title,
        Content = content,
        Duration = 6
    })
end

-- Trim input
local function trim(value)
    return string.gsub(
        tostring(value or ""),
        "^%s*(.-)%s*$",
        "%1"
    )
end

-- Find online friend by username or UserID
local function findOnlineFriend(query)
    query = trim(query)

    if query == "" then
        return nil, nil
    end

    local isUserId = query:match("^%d+$") ~= nil

    for id, friend in pairs(onlineFriends) do
        local matches

        if isUserId then
            matches = id == query
        else
            matches = string.lower(
                tostring(friend.UserName or "")
            ) == string.lower(query)
        end

        if matches then
            return friend, id
        end
    end

    return nil, nil
end

-- Count tracked usernames
local function getTargetCount()
    local count = 0

    for _ in pairs(trackedTargets) do
        count += 1
    end

    return count
end

-- Update watchlist display
local function updateTargetList()
    local lines = {}

    for _, target in pairs(trackedTargets) do
        local status = target.wasListed
            and "Listed online"
            or "Not currently listed"

        table.insert(
            lines,
            target.username .. " | " .. status
        )
    end

    table.sort(lines)

    TargetList:Set({
        Title = "Tracked Friends ("
            .. getTargetCount()
            .. "/"
            .. MAX_TRACKED_TARGETS
            .. ")",

        Content = #lines > 0
            and table.concat(lines, "\n")
            or "No tracked users yet."
    })
end

-- Watchlist presence checks
local function updateTrackedTargets(current)
    local onlineByUsername = {}

    for _, friend in pairs(current) do
        local username = string.lower(
            tostring(friend.UserName or "")
        )

        if username ~= "" then
            onlineByUsername[username] = friend
        end
    end

    for username, target in pairs(trackedTargets) do
        local friend = onlineByUsername[username]

        if friend then
            if not target.wasListed then
                notify(
                    "Friend appeared online!",
                    tostring(friend.UserName or target.username)
                        .. " appeared in your online-friends results."
                )
            end

            target.wasListed = true
            target.missedChecks = 0

            target.username = tostring(
                friend.UserName or target.username
            )

        elseif target.wasListed then
            target.missedChecks += 1

            -- Require two successful missing checks
            -- before resetting the target's listed status.
            if target.missedChecks >= 2 then
                target.wasListed = false
                target.missedChecks = 0
            end
        end
    end

    updateTargetList()
end

-- Refresh online friends
local function updateFriendList()
    local success, result = pcall(function()
        return LocalPlayer:GetFriendsOnlineAsync(200)
    end)

    if not success then
        FriendList:Set({
            Title = "Online Friends",
            Content = "Refresh failed: " .. tostring(result)
        })

        return false
    end

    local current = {}
    local lines = {}

    for _, friend in pairs(result) do
        if friend.IsOnline and friend.VisitorId then
            local id = tostring(friend.VisitorId)

            current[id] = friend

            local username = tostring(
                friend.UserName or "Unknown"
            )

            local activity = "Online"

            if friend.LastLocation then
                activity = "Reported location: "
                    .. tostring(friend.LastLocation)
            end

            if friend.PlaceId then
                activity = activity
                    .. " | Place ID: "
                    .. tostring(friend.PlaceId)
            end

            table.insert(lines, string.format(
                "%s | ID: %s | %s",
                username,
                id,
                activity
            ))
        end
    end

    table.sort(lines)

    if #lines == 0 then
        FriendList:Set({
            Title = "Online Friends",
            Content = "No online friends returned by Roblox."
        })
    else
        FriendList:Set({
            Title = "Online Friends (" .. #lines .. ")",
            Content = table.concat(lines, "\n")
        })
    end

    onlineFriends = current

    -- Watchlist notifications
    if trackerEnabled then
        updateTrackedTargets(current)
    end

    -- Reminder tracking
    if trackerEnabled then
        local now = os.clock()

        for id, friend in pairs(current) do
            if not trackedFriends[id] then
                trackedFriends[id] = {
                    since = now,
                    reminded = false,
                    username = tostring(
                        friend.UserName or "Unknown"
                    )
                }
            end

            local tracked = trackedFriends[id]

            if not tracked.reminded
                and now - tracked.since >= reminderDelay then

                tracked.reminded = true

                notify(
                    "Friend is still listed online",
                    tracked.username
                        .. " has been listed for at least "
                        .. tostring(reminderDelay / 60)
                        .. " minutes since tracking began."
                )
            end
        end

        for id in pairs(trackedFriends) do
            if not current[id] then
                trackedFriends[id] = nil
            end
        end
    end

    return true
end

-- MAIN TAB

MainTab:CreateSection("Friend Activity")

MainTab:CreateButton({
    Name = "Refresh friends",

    Callback = function()
        if updateFriendList() then
            notify(
                "Friend Activity Tracker",
                "Friend list refreshed."
            )
        else
            notify(
                "Refresh failed",
                "Roblox did not return the online-friends list."
            )
        end
    end
})

MainTab:CreateToggle({
    Name = "Enable tracker",
    CurrentValue = false,

    Callback = function(value)
        trackerEnabled = value
        generation += 1

        local thisGeneration = generation

        if not value then
            trackedFriends = {}

            StatusLabel:Set("Tracker: OFF")

            notify(
                "Friend Activity Tracker",
                "Tracking stopped."
            )

            return
        end

        StatusLabel:Set("Tracker: ON")

        notify(
            "Friend Activity Tracker",
            "Tracking started. Refreshing every 30 seconds."
        )

        task.spawn(function()
            while trackerEnabled
                and generation == thisGeneration do

                updateFriendList()
                task.wait(30)
            end
        end)
    end
})

MainTab:CreateLabel(
    "The tracker refreshes every 30 seconds while enabled."
)

MainTab:CreateLabel(
    "Presence information depends on what Roblox returns."
)

-- WATCHLIST TAB

WatchlistTab:CreateSection("Username Watchlist")

WatchlistTab:CreateInput({
    Name = "Friend username",
    PlaceholderText = "Enter exact Roblox username",
    RemoveTextAfterFocusLost = false,

    Callback = function(text)
        targetQuery = text or ""
    end
})

WatchlistTab:CreateButton({
    Name = "Add tracked username",

    Callback = function()
        local username = trim(targetQuery)

        if #username < 3
            or #username > 20
            or not username:match("^[%w_]+$") then

            notify(
                "Watchlist",
                "Enter a valid Roblox username."
            )

            return
        end

        local key = string.lower(username)

        if trackedTargets[key] then
            notify(
                "Watchlist",
                "That username is already tracked."
            )

            return
        end

        if getTargetCount() >= MAX_TRACKED_TARGETS then
            notify(
                "Watchlist",
                "The maximum of 10 usernames has been reached."
            )

            return
        end

        -- Establish the initial status
        if not updateFriendList() then
            notify(
                "Watchlist",
                "Couldn't refresh the online-friends list."
            )

            return
        end

        local alreadyListed = false
        local actualUsername = username

        for _, friend in pairs(onlineFriends) do
            if string.lower(
                tostring(friend.UserName or "")
            ) == key then

                alreadyListed = true
                actualUsername = tostring(friend.UserName)

                break
            end
        end

        trackedTargets[key] = {
            username = actualUsername,
            wasListed = alreadyListed,
            missedChecks = 0
        }

        updateTargetList()

        notify(
            "Watchlist",
            "Added " .. actualUsername .. "."
        )
    end
})

WatchlistTab:CreateInput({
    Name = "Username to remove",
    PlaceholderText = "Enter tracked username",
    RemoveTextAfterFocusLost = false,

    Callback = function(text)
        targetQuery = text or ""
    end
})

WatchlistTab:CreateButton({
    Name = "Remove tracked username",

    Callback = function()
        local username = trim(targetQuery)
        local key = string.lower(username)

        if not trackedTargets[key] then
            notify(
                "Watchlist",
                "That username isn't being tracked."
            )

            return
        end

        trackedTargets[key] = nil

        updateTargetList()

        notify(
            "Watchlist",
            "Removed " .. username .. "."
        )
    end
})

WatchlistTab:CreateLabel(
    "Maximum: 10 usernames."
)

WatchlistTab:CreateLabel(
    "Notifications occur when a watched username appears in your online-friends results."
)

-- SETTINGS TAB

SettingsTab:CreateSection("Reminder Settings")

local reminderOptions = {
    ["5-minute reminder"] = 300,
    ["10-minute reminder"] = 600
}

SettingsTab:CreateDropdown({
    Name = "Reminder interval",

    Options = {
        "5-minute reminder",
        "10-minute reminder"
    },

    CurrentOption = {"5-minute reminder"},
    MultipleOptions = false,

    Callback = function(option)
        if typeof(option) == "table" then
            option = option[1]
        end

        reminderDelay =
            reminderOptions[tostring(option)] or 300

        notify(
            "Reminder Settings",
            "Reminder interval updated."
        )
    end
})

SettingsTab:CreateSection("Friend Status")

SettingsTab:CreateInput({
    Name = "Username or UserID",
    PlaceholderText = "Exact username or numeric UserID",
    RemoveTextAfterFocusLost = false,

    Callback = function(text)
        statusQuery = text or ""
    end
})

SettingsTab:CreateButton({
    Name = "Check friend status",

    Callback = function()
        local query = trim(statusQuery)

        if query == "" then
            notify(
                "Friend Status",
                "Enter a username or UserID first."
            )

            return
        end

        if not updateFriendList() then
            notify(
                "Friend Status",
                "Couldn't refresh the online-friends list."
            )

            return
        end

        local friend = findOnlineFriend(query)

        if friend then
            notify(
                "Friend Status",
                tostring(friend.UserName) .. " is listed online."
            )
        else
            notify(
                "Friend Status",
                "Not listed as online. They may be offline "
                    .. "or their presence may be unavailable."
            )
        end
    end
})

SettingsTab:CreateSection("Game Invites")

SettingsTab:CreateInput({
    Name = "Invite username or UserID",
    PlaceholderText = "Exact username or numeric UserID",
    RemoveTextAfterFocusLost = false,

    Callback = function(text)
        inviteQuery = text or ""
    end
})

SettingsTab:CreateButton({
    Name = "Invite friend",

    Callback = function()
        local query = trim(inviteQuery)

        if query == "" then
            notify(
                "Invite",
                "Enter a username or UserID first."
            )

            return
        end

        if not updateFriendList() then
            notify(
                "Invite",
                "Couldn't refresh the online-friends list."
            )

            return
        end

        local selectedFriend = findOnlineFriend(query)

        if not selectedFriend then
            notify(
                "Invite",
                "No matching online friend was found."
            )

            return
        end

        local friendId = tonumber(selectedFriend.VisitorId)

        if not friendId then
            notify(
                "Invite",
                "Invalid friend UserID."
            )

            return
        end

        local canCheck, canInvite = pcall(function()
            return SocialService:CanSendGameInviteAsync(
                LocalPlayer,
                friendId
            )
        end)

        if not canCheck or not canInvite then
            notify(
                "Invite",
                "Roblox says this friend can't be invited right now."
            )

            return
        end

        local options = Instance.new("ExperienceInviteOptions")
        options.InviteUser = friendId
        options.PromptMessage = "Invite this friend to join me!"

        local inviteSuccess, inviteError = pcall(function()
            SocialService:PromptGameInvite(
                LocalPlayer,
                options
            )
        end)

        if inviteSuccess then
            notify(
                "Invite",
                "Roblox's invite prompt was opened."
            )
        else
            notify(
                "Invite failed",
                tostring(inviteError)
            )
        end
    end
})

-- SCROLLING SUPPORT
-- Configure Rayfield's vertical content ScrollingFrames.
-- Do not alter horizontal tab selectors.

local function configureScrollingFrames(container)
    local success, descendants = pcall(function()
        return container:GetDescendants()
    end)

    if not success then
        return
    end

    for _, object in ipairs(descendants) do
        if object:IsA("ScrollingFrame") then
            local verticalLayout = false

            for _, child in ipairs(object:GetChildren()) do
                if child:IsA("UIListLayout")
                    and child.FillDirection == Enum.FillDirection.Vertical then

                    verticalLayout = true
                    break
                end
            end

            if verticalLayout then
                pcall(function()
                    object.Active = true
                    object.ScrollingEnabled = true
                    object.ScrollingDirection =
                        Enum.ScrollingDirection.Y

                    object.AutomaticCanvasSize =
                        Enum.AutomaticSize.Y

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

-- Rayfield may parent its GUI to CoreGui or PlayerGui.
task.spawn(function()
    for _ = 1, 20 do
        configureScrollingFrames(CoreGui)
        configureScrollingFrames(LocalPlayer:WaitForChild("PlayerGui"))

        task.wait(0.5)
    end
end)

-- Initial friend list refresh
updateFriendList()

notify(
    "Friend Activity Tracker",
    "Loaded successfully."
)
