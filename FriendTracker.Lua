
-- Friend Activity Tracker
-- Online-friend tracking and manual status checks.

local Players = game:GetService("Players")
local SocialService = game:GetService("SocialService")

local LocalPlayer = Players.LocalPlayer

-- Load Rayfield
local Rayfield = loadstring(game:HttpGet(
    "https://sirius.menu/rayfield"
))()

local Window = Rayfield:CreateWindow({
    Name = "Friend Activity Tracker",
    LoadingTitle = "Friend Tracker",
    LoadingSubtitle = "Online friends",
    ConfigurationSaving = {
        Enabled = false
    },
    KeySystem = false
})

local Tab = Window:CreateTab("Tracker")

local trackerEnabled = false
local reminderDelay = 300
local generation = 0

local onlineFriends = {}
local trackedFriends = {}
local inviteQuery = ""

local FriendList = Tab:CreateParagraph({
    Title = "Online Friends",
    Content = "Press Refresh to load your online friends."
})

local StatusLabel = Tab:CreateLabel("Tracker: OFF")

local function notify(title, content)
    Rayfield:Notify({
        Title = title,
        Content = content,
        Duration = 6
    })
end

local function updateFriendList()
    local success, result = pcall(function()
        return LocalPlayer:GetFriendsOnlineAsync(200)
    end)

    if not success then
        FriendList:Set({
            Title = "Online Friends",
            Content = "Couldn't retrieve friends: " .. tostring(result)
        })
        return false
    end

    local current = {}
    local lines = {}

    for _, friend in ipairs(result) do
        if friend.IsOnline then
            local id = tostring(friend.VisitorId)

            current[id] = friend

            local activity = "Online"

            if friend.PlaceId then
                activity = "Playing: " ..
                    tostring(friend.LastLocation or "Unknown experience")
            elseif friend.LastLocation then
                activity = "Online: " .. tostring(friend.LastLocation)
            end

            table.insert(lines, string.format(
                "%s | ID: %s | %s",
                tostring(friend.UserName),
                id,
                activity
            ))
        end
    end

    table.sort(lines)

    if #lines == 0 then
        FriendList:Set({
            Title = "Online Friends",
            Content = "No online friends found.\nOffline friends aren't returned by this API."
        })
    else
        FriendList:Set({
            Title = "Online Friends (" .. #lines .. ")",
            Content = table.concat(lines, "\n")
        })
    end

    onlineFriends = current

    if trackerEnabled then
        local now = os.clock()

        for id, friend in pairs(current) do
            if not trackedFriends[id] then
                trackedFriends[id] = {
                    since = now,
                    reminded = false,
                    username = friend.UserName
                }
            end

            local tracked = trackedFriends[id]

            if not tracked.reminded
                and now - tracked.since >= reminderDelay then

                tracked.reminded = true

                notify(
                    "Friend is still online",
                    tracked.username .. " is still online."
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
Tab:CreateDropdown({
    Name = "Reminder delay",
    Options = {"300 seconds", "600 seconds"},
    CurrentOption = {"300 seconds"},
    MultipleOptions = false,

    Callback = function(option)
        if typeof(option) == "table" then
            option = option[1]
        end

        reminderDelay =
            tonumber(string.match(tostring(option), "%d+")) or 300
    end
})

-- Refresh friends
Tab:CreateButton({
    Name = "Refresh friends",

    Callback = function()
        if updateFriendList() then
            notify("Friend Tracker", "Friend list refreshed.")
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
            notify("Friend Tracker", "Tracking stopped.")
            return
        end

        StatusLabel:Set("Tracker: ON")
        notify("Friend Tracker", "Tracking started.")

        task.spawn(function()
            while trackerEnabled
                and generation == thisGeneration do

                updateFriendList()
                task.wait(30)
            end
        end)
    end
})

-- Username / UserID input
Tab:CreateInput({
    Name = "Friend username or UserID",
    PlaceholderText = "Exact username or numeric UserID",
    RemoveTextAfterFocusLost = false,

    Callback = function(text)
        inviteQuery = text
    end
})

-- NEW: Check friend status
Tab:CreateButton({
    Name = "Check friend status",

    Callback = function()
        local query = string.gsub(
            inviteQuery,
            "^%s*(.-)%s*$",
            "%1"
        )

        if query == "" then
            notify("Friend Status", "Enter a username or UserID first.")
            return
        end

        if not updateFriendList() then
            notify("Friend Status", "Couldn't refresh the online-friends list.")
            return
        end

        for id, friend in pairs(onlineFriends) do
            local matches

            if query:match("^%d+$") then
                matches = id == query
            else
                matches = string.lower(tostring(friend.UserName))
                    == string.lower(query)
            end

            if matches then
                notify(
                    "Friend Status",
                    tostring(friend.UserName) .. " is ONLINE."
                )
                return
            end
        end

        notify(
            "Friend Status",
            "Not listed as online. They may be offline or their presence may be unavailable."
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
            notify("Invite", "Enter a username or UserID first.")
            return
        end

        local selectedFriend = nil

        for id, friend in pairs(onlineFriends) do
            if query:match("^%d+$") then
                if id == query then
                    selectedFriend = friend
                    break
                end
            elseif string.lower(tostring(friend.UserName))
                == string.lower(query) then

                selectedFriend = friend
                break
            end
        end

        if not selectedFriend then
            notify("Invite", "No matching online friend found.")
            return
        end

        local friendId = tonumber(selectedFriend.VisitorId)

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
        options.PromptMessage = "Join me in this experience!"

        local inviteSuccess, inviteError = pcall(function()
            SocialService:PromptGameInvite(LocalPlayer, options)
        end)

        if inviteSuccess then
            notify("Invite", "Roblox's invite prompt was opened.")
        else
            notify("Invite failed", tostring(inviteError))
        end
    end
})

updateFriendList()
