
-- Friend Activity Tracker
-- Full friends list, visible presence, username watchlist,
-- reminders, invitations and scrollable Rayfield interface.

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
    LoadingSubtitle = "Friend activity",
    ConfigurationSaving = {
        Enabled = false
    },
    KeySystem = false
})

-- Tabs
local MainTab = Window:CreateTab("Main")
local WatchlistTab = Window:CreateTab("Watchlist")
local SettingsTab = Window:CreateTab("Settings")

-- State
local trackerEnabled = false
local reminderDelay = 300
local generation = 0

local allFriends = {}
local onlineFriends = {}
local trackedFriends = {}
local trackedTargets = {}

local statusQuery = ""
local inviteQuery = ""
local targetQuery = ""

local MAX_TRACKED_TARGETS = 10

-- UI
local FriendList = MainTab:CreateParagraph({
    Title = "Friends",
    Content = "Press Refresh to load your friends."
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

local function trim(value)
    return string.gsub(
        tostring(value or ""),
        "^%s*(.-)%s*$",
        "%1"
    )
end

-- Determine visible status
local function getFriendStatus(friend)
    if not friend then
        return "Offline"
    end

    -- LocationType 0 represents the mobile website.
    if friend.LocationType == 0 then
        return "Online In Website"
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

-- Retrieve the full friends list
local function fetchAllFriends()
    local success, result = pcall(function()
        local pages = Players:GetFriendsAsync(LocalPlayer.UserId)
        local friends = {}

        repeat
            local page = pages:GetCurrentPage()

            for _, friend in ipairs(page) do
                local id = tostring(friend.Id)

                friends[id] = {
                    Id = id,
                    Username = tostring(friend.Username or "Unknown")
                }
            end

            if not pages.IsFinished then
                pages:AdvanceToNextPageAsync()
            end
        until pages.IsFinished

        return friends
    end)

    if not success then
        return false, result
    end

    return true, result
end

-- Retrieve online friends
local function fetchOnlineFriends()
    local success, result = pcall(function()
        return LocalPlayer:GetFriendsOnlineAsync(200)
    end)

    if not success then
        return false, result
    end

    local friends = {}

    for _, friend in pairs(result) do
        if friend.IsOnline == true and friend.VisitorId then
            friends[tostring(friend.VisitorId)] = friend
        end
    end

    return true, friends
end

-- Find a friend by exact username or UserID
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

-- Update the friend list display
local function updateFriendDisplay()
    local lines = {}
    local onlineCount = 0

    for id, friend in pairs(allFriends) do
        local presence = onlineFriends[id]
        local status = getFriendStatus(presence)

        if presence then
            onlineCount += 1
        end

        table.insert(lines, {
            username = friend.Username,
            text = friend.Username .. " | " .. status
        })
    end

    table.sort(lines, function(a, b)
        return string.lower(a.username)
            < string.lower(b.username)
    end)

    local output = {}

    for _, entry in ipairs(lines) do
        table.insert(output, entry.text)
    end

    FriendList:Set({
        Title = "Friends (" .. onlineCount
            .. " online / " .. #lines .. " total)",

        Content = #output > 0
            and table.concat(output, "\n")
            or "Your friends list is empty."
    })
end

-- Watchlist count
local function getTargetCount()
    local count = 0

    for _ in pairs(trackedTargets) do
        count += 1
    end

    return count
end

-- Update watchlist display
local function updateTargetDisplay()
    local lines = {}

    for _, target in pairs(trackedTargets) do
        local status = target.wasListed
            and "Online"
            or "Offline"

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

-- Check watched usernames against visible online results
local function updateTrackedTargets()
    local onlineByUsername = {}

    for _, friend in pairs(onlineFriends) do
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
                        .. " is now listed as online."
                )
            end

            target.wasListed = true
            target.missedChecks = 0

            target.username = tostring(
                friend.UserName or target.username
            )

        elseif target.wasListed then
            target.missedChecks += 1

            if target.missedChecks >= 2 then
                target.wasListed = false
                target.missedChecks = 0
            end
        end
    end

    updateTargetDisplay()
end

-- Refresh everything
local function updateFriendList()
    local friendsSuccess, friendsResult = fetchAllFriends()

    if not friendsSuccess then
        notify(
            "Friend Activity Tracker",
            "Couldn't retrieve your friends list: "
                .. tostring(friendsResult)
        )

        return false
    end

    local onlineSuccess, onlineResult = fetchOnlineFriends()

    if not onlineSuccess then
        notify(
            "Friend Activity Tracker",
            "Couldn't retrieve online presence: "
                .. tostring(onlineResult)
        )

        return false
    end

    allFriends = friendsResult
    onlineFriends = onlineResult

    updateFriendDisplay()

    if trackerEnabled then
        updateTrackedTargets()

        local now = os.clock()

        -- Start and update reminders for visible online friends
        for id, friend in pairs(onlineFriends) do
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
                        .. " has been listed online for at least "
                        .. tostring(reminderDelay / 60)
                        .. " minutes."
                )
            end
        end

        -- Remove friends no longer returned as online
        for id in pairs(trackedFriends) do
            if not onlineFriends[id] then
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
            "Tracking started."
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
    "Refreshes every 30 seconds while tracking is enabled."
)

MainTab:CreateLabel(
    "Only visible online presence counts as online."
)

-- WATCHLIST TAB

WatchlistTab:CreateSection("Username Watchlist")

WatchlistTab:CreateInput({
    Name = "Friend username",
    PlaceholderText = "Exact Roblox username",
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
                "Maximum of 10 usernames reached."
            )

            return
        end

        if not updateFriendList() then
            notify(
                "Watchlist",
                "Couldn't refresh the friends list."
            )

            return
        end

        -- Only allow usernames found in the actual friends list
        local isFriend = false
        local actualUsername = username

        for _, friend in pairs(allFriends) do
            if string.lower(friend.Username) == key then
                isFriend = true
                actualUsername = friend.Username
                break
            end
        end

        if not isFriend then
            notify(
                "Watchlist",
                "That username wasn't found in your friends list."
            )

            return
        end

        local alreadyOnline = false

        for _, friend in pairs(onlineFriends) do
            if string.lower(
                tostring(friend.UserName or "")
            ) == key then

                alreadyOnline = true
                break
            end
        end

        trackedTargets[key] = {
            username = actualUsername,
            wasListed = alreadyOnline,
            missedChecks = 0
        }

        updateTargetDisplay()

        notify(
            "Watchlist",
            "Added " .. actualUsername .. "."
        )
    end
})

WatchlistTab:CreateInput({
    Name = "Username to remove",
    PlaceholderText = "Tracked username",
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

        updateTargetDisplay()

        notify(
            "Watchlist",
            "Removed " .. username .. "."
        )
    end
})

WatchlistTab:CreateLabel(
    "Maximum of 10 friends."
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
                "Couldn't refresh the friends list."
            )

            return
        end

        local isUserId = query:match("^%d+$") ~= nil
        local found = false
        local username = query

        for id, friend in pairs(allFriends) do
            local matches

            if isUserId then
                matches = id == query
            else
                matches = string.lower(friend.Username)
                    == string.lower(query)
            end

            if matches then
                found = true
                username = friend.Username

                local presence = onlineFriends[id]

                notify(
                    "Friend Status",
                    username .. ": " .. getFriendStatus(presence)
                )

                break
            end
        end

        if not found then
            notify(
                "Friend Status",
                "That username wasn't found in your friends list."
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
                "Couldn't refresh the friends list."
            )

            return
        end

        local selectedFriend = findOnlineFriend(query)

        if not selectedFriend then
            notify(
                "Invite",
                "No matching visible online friend found."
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

-- SCROLLBAR AND TOUCHPAD SUPPORT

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

task.spawn(function()
    for _ = 1, 20 do
        configureScrollingFrames(CoreGui)

        configureScrollingFrames(
            LocalPlayer:WaitForChild("PlayerGui")
        )

        task.wait(0.5)
    end
end)

-- Initial load
if updateFriendList() then
    notify(
        "Friend Activity Tracker",
        "Loaded successfully."
    )
end
