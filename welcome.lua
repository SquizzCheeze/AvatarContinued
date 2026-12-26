--[[ Avatar Continued -- welcome / release notes

    The first-run greeting and the "what changed" note after an update. One
    frame serves both: they differ only in their heading and body, and both are
    "say this once, then never again".

    Ported from SquizzFrames' Modules/Welcome/Welcome.lua, which was itself
    ported from Squizzumables' Core/Welcome.lua. The details those two learned
    the hard way come with it: the scrolling body, the three-way
    first-run/update/nothing decision, and the seen-version key read straight
    off the SavedVariable root.

    WHY THE NOTES ARE DUPLICATED HERE rather than read from changelog.txt: an
    addon cannot read its own text files at runtime, so anything shown in game
    has to live in Lua. This is a HIGHLIGHT list, not a changelog. Keep it to
    what a player would notice.
]]

local addon_name = ...;
local Addon = _G[addon_name];
if not Addon then return; end

-- Highlights per version, newest first, keyed by the .toc Version string.
-- ADD AN ENTRY AS PART OF RELEASING -- see CLAUDE.md's Releasing section.
-- A version with no entry still shows the update note, just without bullets.
local RELEASE_NOTES = {
    ["1.17"] = {
        "Your avatar now dances for the 40 seconds of Bloodlust or Heroism, in combat too. Pick another animation, or None, under Animation in /avatar.",
    },
    ["1.15"] = {
        "Ready for patch 12.1.7.",
    },
    ["1.14"] = {
        "New Dressing Room page (/avatar): try on any appearance in the game, collected or not, and whole armour sets.",
        "Save what you make as a look and wear it on your avatar from the Outfits page, per specialization too. Looks are shared by all your characters.",
    },
    ["1.13"] = {
        "WoW Forever: your chosen profile (such as the Global Profile) now stays chosen after a /reload.",
    },
    ["1.12"] = {
        "Now runs on WoW Forever as well as retail.",
    },
    ["1.11"] = {
        "Your avatar reacts to what happens: it dances when you finish a key or earn an achievement and falls down when you die. Change or turn off each reaction under Animation.",
        "A different outfit for each specialization: tick the option under Outfits, pick a spec from its icons and choose its outfit, with a preview, without switching spec.",
        "19 new animations for your pose and reactions, including Wave, Cheer, Laugh, Salute, Sit, Kneel and Lie Down.",
    },
    ["1.10"] = {
        "Fixed the avatar sometimes ignoring your Avatar Opacity and showing at full opacity.",
    },
    ["1.9"] = {
        "/rl now reloads your interface, the same as /reload. It is only claimed if no other addon already provides it.",
        "Supports patch 12.1.5 as well as 12.1.0.",
    },
    ["1.8"] = {
        "When Avatar Continued updates at the same time as SquizzFrames or Squizzumables, their update notes now appear one after another instead of on top of each other.",
    },
    ["1.7"] = {
        "This window is new: a short note about what changed, once per update. Type /avatar notes to see it again.",
        "Hide Avatar in Combat now actually hides it.",
        "Light colour swatches, creating a profile and deleting a profile all work again.",
        "The Avatar Continued entry under Options > AddOns no longer leaves the settings window stranded off screen.",
        "Opening the settings no longer nudges your saved values, such as avatar facing.",
    },
};

local function CurrentVersion()
    return (C_AddOns and C_AddOns.GetAddOnMetadata
        and C_AddOns.GetAddOnMetadata(addon_name, "Version")) or "?";
end

-- Same palette as the settings window.
local ACCENT = { 0.78, 0.65, 0.30 };

local frame;

-- ONE UPDATE NOTE AT A TIME, across all of the Squizz addons.
--
-- SquizzFrames, Squizzumables and Avatar Continued each carry a copy of this
-- window, and the copies were identical: same size, same spot, same DIALOG
-- strata, same frame level. Frames that tie on strata and level have no defined
-- draw order, so when two of them updated at the same login their notes drew
-- through each other and flickered as the order flipped.
--
-- The queue lives in _G and is created by whichever addon loads first. Notes
-- that come due at login wait behind one already on screen and appear when it
-- closes; notes opened by hand (/avatar notes) show straight away, on top.
--
-- KEEP THIS BLOCK IDENTICAL IN ALL THREE ADDONS. They share the table, so its
-- shape is an interface between them.
local NotesQueue = _G.SquizzNotesQueue or { pending = {} };
_G.SquizzNotesQueue = NotesQueue;

local function PresentNotes(f, queued)
    local active = NotesQueue.active;
    if queued and active and active ~= f and active:IsShown() then
        for _, waiting in ipairs(NotesQueue.pending) do
            if waiting == f then return; end
        end
        table.insert(NotesQueue.pending, f);
        return;
    end
    NotesQueue.active = f;
    f:Show();
    f:Raise();
end

local function OnNotesHidden(f)
    if NotesQueue.active ~= f then return; end
    NotesQueue.active = nil;
    local nextFrame = table.remove(NotesQueue.pending, 1);
    if nextFrame then
        PresentNotes(nextFrame, false);
    end
end

-- Narrower than the frame by the scroll bar's gutter, so a long note is not
-- drawn underneath it.
local BODY_WIDTH = 404;

local function BuildFrame()
    if frame then return frame; end

    frame = CreateFrame("Frame", "AvatarContinuedWelcome", UIParent, "BackdropTemplate");
    frame:SetSize(460, 320);
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 60);
    frame:SetFrameStrata("DIALOG");
    frame:SetMovable(true);
    frame:EnableMouse(true);
    frame:RegisterForDrag("LeftButton");
    frame:SetScript("OnDragStart", frame.StartMoving);
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing);
    frame:SetBackdrop({
        bgFile   = "Interface\\BUTTONS\\WHITE8X8",
        edgeFile = "Interface\\BUTTONS\\WHITE8X8",
        edgeSize = 1,
    });
    frame:SetBackdropColor(0.05, 0.05, 0.06, 0.97);
    frame:SetBackdropBorderColor(0.3, 0.3, 0.35, 1);
    frame:Hide();

    -- Escape closes it, like any other dialog.
    table.insert(UISpecialFrames, "AvatarContinuedWelcome");

    -- Clicking a notes window brings it in front of any other one, and closing
    -- it lets the next queued note through (see NotesQueue).
    frame:SetToplevel(true);
    frame:HookScript("OnHide", OnNotesHidden);

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge");
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -16);
    title:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3], 1);
    frame.title = title;

    -- THE NOTES SCROLL, and that is not optional.
    --
    -- Squizzumables first shipped this as one FontString on a fixed-height
    -- frame, which silently relied on every release having few enough bullets
    -- to fit. The release with eight ran under the buttons and off the bottom,
    -- and the last three were unreachable. Nothing warns you: the text simply
    -- draws outside its parent.
    --
    -- Bounded between the title and the buttons rather than sized to the text,
    -- so however long a future release's notes are, the frame stays put and the
    -- buttons stay reachable.
    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate");
    scroll:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -12);
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -26, 52);
    frame.scroll = scroll;

    local content = CreateFrame("Frame", nil, scroll);
    content:SetSize(BODY_WIDTH, 1);
    scroll:SetScrollChild(content);
    frame.content = content;

    local body = content:CreateFontString(nil, "OVERLAY", "GameFontNormal");
    body:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0);
    body:SetWidth(BODY_WIDTH);
    body:SetJustifyH("LEFT");
    body:SetJustifyV("TOP");
    body:SetSpacing(4);
    body:SetTextColor(0.85, 0.85, 0.85, 1);
    frame.body = body;

    local settingsButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate");
    settingsButton:SetSize(130, 24);
    settingsButton:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 18, 16);
    settingsButton:SetText("Open Settings");
    settingsButton:SetScript("OnClick", function()
        frame:Hide();
        Addon:ShowOptions();
    end);

    local closeButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate");
    closeButton:SetSize(90, 24);
    closeButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -18, 16);
    closeButton:SetText("Close");
    closeButton:SetScript("OnClick", function() frame:Hide(); end);

    return frame;
end

-- queued: true for the automatic login note, which waits its turn behind
-- another addon's note; false/nil when opened by hand.
local function Show(titleText, bodyText, queued)
    local f = BuildFrame();
    f.title:SetText(titleText);
    f.body:SetText(bodyText);

    -- Size the scroll child to the text, AFTER SetText so the height is the
    -- wrapped height rather than the pre-layout one. Without this the child
    -- keeps its placeholder height of 1, the scroll frame decides there is
    -- nothing to scroll, and the overflow bug comes straight back.
    f.content:SetHeight(math.max(1, f.body:GetStringHeight() + 4));

    -- Back to the top: the frame is reused, so re-opening it through
    -- /avatar notes would otherwise restore wherever the last read was left.
    f.scroll:SetVerticalScroll(0);

    PresentNotes(f, queued);
end

-- The greeting for someone who has never run the addon.
local function ShowFirstRun(queued)
    Show("Welcome to Avatar Continued",
        "Avatar Continued puts your character on screen as part of your UI.\n\n"
     .. "To place it, type /avatar unlock. Drag with the left mouse button to move it, "
     .. "drag with the right to resize it, and use the mouse wheel to turn it. "
     .. "Type /avatar lock when you are done.\n\n"
     .. "Everything else is under /avatar: lighting, pose, which parts of your gear show, "
     .. "and your saved Wardrobe outfits, with a live preview as you change them.", queued);
end

-- The note after updating.
local function ShowUpdated(version, queued)
    local notes = RELEASE_NOTES[version];
    local body = "Avatar Continued has been updated to " .. version .. ".\n\n";
    if notes then
        for _, line in ipairs(notes) do
            body = body .. "- " .. line .. "\n";
        end
        body = body .. "\nThe full changelog is in changelog.txt in the addon folder.";
    else
        body = body .. "See changelog.txt in the addon folder for what changed.";
    end
    Show("Avatar Continued updated", body, queued);
end

-- Decide which, if either, to show.
--
-- Reads its key STRAIGHT OFF AvatarDB, never through the profile, so a profile
-- switch or copy cannot re-greet somebody who has been using the addon for
-- months.
local function CheckVersion()
    if not AvatarDB then return; end
    local version = CurrentVersion();
    local seen = AvatarDB.lastSeenVersion;

    if seen == nil then
        -- No record at all: either a genuinely new install, or an upgrade from
        -- a version that predates this file. Addon.hadSavedVariables, taken at
        -- the top of OnInitialize, is the only thing that can still tell them
        -- apart -- see the comment there for why it cannot be read any earlier
        -- or later. The original Avatar addon used the same AvatarDB, so its
        -- players correctly read as upgraders.
        if Addon.hadSavedVariables then
            ShowUpdated(version, true);
        else
            ShowFirstRun(true);
        end
    elseif seen ~= version then
        ShowUpdated(version, true);
    end

    AvatarDB.lastSeenVersion = version;
end

-- After PLAYER_LOGIN so AceDB has created AvatarDB, and on a delay so it does
-- not land in the middle of the loading screen.
local loader = CreateFrame("Frame");
loader:RegisterEvent("PLAYER_LOGIN");
loader:SetScript("OnEvent", function()
    C_Timer.After(4, CheckVersion);
end);

-- /avatar notes re-opens the current release notes on demand.
function Addon:ShowReleaseNotes()
    ShowUpdated(CurrentVersion());
end

function Addon:ShowWelcome()
    ShowFirstRun();
end
