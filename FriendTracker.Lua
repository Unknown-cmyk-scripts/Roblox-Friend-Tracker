
-- Friend Activity Tracker V4
-- Username-only watchlist, online notifications,
-- online-friend tracking and manual status checks.

local Players = game:GetService("Players")
local SocialService = game:GetService("SocialService")

local LocalPlayer = Players.LocalPlayer

-- Load Rayfield
local Rayfield = loadstring(game:HttpGet(
    "https://sirius.menu/rayfield"
))()

local Window = Rayfield:CreateWindow({
    Name = "Friend Activity Tracker V4",
    LoadingTitle = "Friend Tracker",
    LoadingSubtitle = "Online friends",
    ConfigurationSaving = {
        Enabled = false
    },
    KeySystem = false
})

local Tab = Window:CreateTab("Tracker")

-- Settings
local trackerEnabled = false
local reminderDelay = 300
local generation = 0

local onlineFriends = {}
local trackedFriends = {}
local trackedTargets = {}

local inviteQuery = ""
local targetQuery = ""

local MAX_TRACKED_TARGETS = 10

-- UI elements
local FriendList = Tab:CreateParagraph({
    Title = "Online Friends",
    Content = "Press Refresh to load your online friends."
})

local TargetList = Tab:CreateParagraph({
    Title = "Tracked Friends (0/10)",
    Content = "No tracked users yet."
})

local StatusLabel = Tab:CreateLabel("Tracker: OFF")

-- Notifications
local function notify(title, content)
    Rayfield:Notify({
        Title = title,
        Content = content,
        Duration = 6
    })
end

-- Find online friend by exact username or UserID
local function findOnlineFriend(query)
    local isUserId = query:match("^%d+$") ~= nil

    for id, friend in pairs(onlineFriends) do
        local matches

        if isUserId then
            matches = id == query
        else
            matches = string.lower(tostring(friend.UserName or ""))
                == string.lower(query)
        end

        if matches then
            return friend, id
        end
    end

    return nil, nil
end

-- Update watchlist display
local function updateTargetList()
    local lines = {}
    local count = 0

    for _, target in pairs(trackedTargets) do
        count += 1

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
        Title = "Tracked Friends (" .. count .. "/" .. MAX_TRACKED_TARGETS .. ")",
        Content = #lines > 0
            and table.concat(lines, "\n")
            or "No tracked users yet."
    })
end

-- Check watched usernames against online friends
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

            -- Require two successful missing checks
            -- before allowing another appearance notification.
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
        onlineFriends = {}

        FriendList:Set({
            Title = "Online Friends",
            Content = "Couldn't retrieve friends: "
                .. tostring(result)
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
            Content = "No online friends found.\n"
                .. "Offline friends aren't returned by this API."
        })
    else
        FriendList:Set({
            Title = "Online Friends (" .. #lines .. ")",
            Content = table.concat(lines, "\n")
        })
    end

    onlineFriends = current

    -- Update username watchlist
    if trackerEnabled then
        updateTrackedTargets(current)
    end

    -- Existing reminder tracking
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
                    "Friend is still online",
                    tracked.username
                        .. " has been listed as online for at least "
                        .. tostring(math.floor(reminderDelay / 60))
                        .. " minutes."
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

-- Reminder interval
local reminderOptions = {
    ["5-minute reminder"] = 300,
    ["10-minute reminder"] = 600
}

Tab:CreateDropdown({
    Name = "Reminder delay",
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

        reminderDelay = reminderOptions[tostring(option)] or 300
    end
})

-- Refresh friends
Tab:CreateButton({
    Name = "Refresh friends",

    Callback = function()
        if updateFriendList() then
            notify(
                "Friend Tracker",
                "Friend list refreshed."
            )
        end
    end
})

-- Enable / disable tracker
Tab:CreateToggle({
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
                "Friend Tracker",
                "Tracking stopped."
            )

            return
        end

        StatusLabel:Set("Tracker: ON")

        notify(
            "Friend Tracker",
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

-- Existing username / UserID input
Tab:CreateInput({
    Name = "Friend username or UserID",
    PlaceholderText = "Exact username or numeric UserID",
    RemoveTextAfterFocusLost = false,

    Callback = function(text)
        inviteQuery = text or ""
    end
})

-- Check friend status
Tab:CreateButton({
    Name = "Check friend status",

    Callback = function()
        local query = string.gsub(
            inviteQuery,
            "^%s*(.-)%s*$",
            "%1"
        )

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
                tostring(friend.UserName) .. " is ONLINE."
            )
            return
        end

        notify(
            "Friend Status",
            "Not listed as online. They may be offline "
                .. "or their presence may be unavailable."
        )
    end
})

-- Username watchlist input
Tab:CreateInput({
    Name = "Tracked Friend Username",
    PlaceholderText = "Enter exact Roblox username",
    RemoveTextAfterFocusLost = false,

    Callback = function(text)
        targetQuery = text or ""
    end
})

-- Add tracked username
Tab:CreateButton({
    Name = "Add tracked user",

    Callback = function()
        local username = string.gsub(
            targetQuery,
            "^%s*(.-)%s*$",
            "%1"
        )

        if #username < 3 or #username > 20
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
                "This username is already tracked."
            )
            return
        end

        local count = 0

        for _ in pairs(trackedTargets) do
            count += 1
        end

        if count >= MAX_TRACKED_TARGETS then
            notify(
                "Watchlist",
                "Maximum of 10 users reached."
            )
            return
        end

        -- Establish initial online status
        if not updateFriendList() then
            notify(
                "Watchlist",
                "Couldn't refresh the friend list."
            )
            return
        end

        local alreadyOnline = false
        local actualUsername = username

        for _, friend in pairs(onlineFriends) do
            if string.lower(tostring(friend.UserName or "")) == key then
                alreadyOnline = true
                actualUsername = tostring(friend.UserName)
                break
            end
        end

        trackedTargets[key] = {
            username = actualUsername,
            wasListed = alreadyOnline,
            missedChecks = 0
        }

        updateTargetList()

        notify(
            "Watchlist",
            "Added " .. actualUsername .. "."
        )
    end
})

-- Remove tracked username
Tab:CreateButton({
    Name = "Remove tracked user",

    Callback = function()
        local username = string.gsub(
            targetQuery,
            "^%s*(.-)%s*$",
            "%1"
        )

        local key = string.lower(username)

        if not trackedTargets[key] then
            notify(
                "Watchlist",
                "Username isn't being tracked."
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

-- Invite friend
Tab:CreateButton({
    Name = "Invite friend",

    Callback = function()
        local query = string.gsub(
            inviteQuery,
            "^%s*(.-)%s*$",
            "%1"
        )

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
                "Couldn't refresh the friend list."
            )
            return
        end

        local selectedFriend = findOnlineFriend(query)

        if not selectedFriend then
            notify(
                "Invite",
                "No matching online friend found."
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

-- Initial refresh
updateFriendList()
