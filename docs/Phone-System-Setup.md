# Phone System Setup

This guide documents the current phone stack (server + client) and the UI tags required for all features.

## Runtime Architecture

### Server
- **src/server/PhoneService.luau** — owns call state, messaging, block rules, and settings. Persists conversations, blocked users, and settings in DataStore (PhoneData_v1). Exposes snapshots via PhoneRemotes.

### Client scripts
| Script | Responsibility |
|---|---|
| **Cellphone.client.luau** | Thin controller: phone open/close state, panel visibility, navigation history |
| **PhonePanels.client.luau** | All phone panel content: contacts list, messages, call history, messenger thread, call UI, settings toggles, on-screen keyboard, all phone button wiring |
| **PhoneHud.client.luau** | HUD-level wiring: PhoneTrigger button, StartMenu toggle, EmotesGUI, QuestGUI, SettingsGUI, keyboard shortcuts (P / Escape) |
| **PhoneMap.client.luau** | Map minimap: ViewportFrame + WorldModel clone, PlayerArrow heading updates, MapEnsureInit BindableFunction |
| **JobPanel.client.luau** | JobsGUI and LevelsGUI display |

## Core Features

- Phone open/close sync with server snapshot state.
- App routing: home, contacts, messenger, map, phone, settings.
- Contacts and messages list filters (All and Latest).
- Session call history for InOutCalls panel.
- Conversation unread counters and app badge updates.
- Text filtering for messages (Roblox TextService filter pipeline on server).
- Incoming-call non-intrusive mode: top notification can show while full phone UI stays closed.
- Settings toggles:
- Block incoming calls.
- Block incoming messages.
- Verification state refresh (gamepass ownership check).
- Map app minimap via ViewportFrame + WorldModel clone of Workspace.MapFolder.

## Data and Persistence

Stored per player:
- settings.blockIncomingCalls
- settings.blockIncomingMessages
- blockedUserIds
- conversations

Session-only (not persisted):
- callHistory entries shown in InOutCalls.

Message retention rules:
- Retention window: 7 days.
- Max messages per thread: 120.
- Max message length: 180 chars.

## Phone Remote Actions

Handled by PhoneService action router:
- ToggleOpen
- SetOpen
- ClosePhone
- ReturnHome
- OpenApp
- StartCall
- AcceptCall
- DeclineCall
- EndCall
- CancelCall
- ToggleBlockUser
- ToggleBlockCalls
- SetBlockCalls
- ToggleBlockMessages
- SetBlockMessages
- RequestVerificationRefresh
- SendMessage
- OpenConversation
- RequestSync

## UI Tags and Their Behavior

Main app open buttons:
- ContactsButton -> opens contacts app.
- MessengerButton -> opens messenger app.
- SettingsButton -> opens settings app.
- MapGUIButton -> opens map app.
- MarketHome -> returns to home and shows Realty panel state.

Main app tagged panel visibility:
- ContactsGUI
- MessengerGUI
- SettingsGUI
- MapGUI
- RealtyGUI

Call/messenger flow tags:
- InOutCallsButton -> opens phone app and switches to InOutCalls subview.
- GoToMessenger -> opens messenger for target user id (UserId attribute).

Navigation tags:
- PhoneBackButton -> app history back.
- PhoneHomeButton -> return to home app.
- ClosePhoneButton -> visible only when phone is open.
- ClosePhoneGUI -> visible only when phone is open and fires ClosePhone action.

## Map Minimap Requirements

For map minimap to render:
- Workspace must contain MapFolder with map geometry children.
- A tagged MapGUI instance must exist under PlayerGui phone hierarchy.
- The tagged object can be:
- The ViewportFrame itself, or
- A container that has a descendant named MapFrame (ViewportFrame).
- Optional PlayerArrow GuiObject should exist in the same hierarchy for heading indicator.

## Settings Panel Requirements

Inside the Settings app frame:
- ToggleButtonBlockCalls
- ToggleButtonBlockMessages
- ToggleButtonVerification
- Optional VerificationBadge
- Optional Time label for clock text sync

## Troubleshooting

Phone UI does not react:
- Verify PhoneService.Init() runs in src/server/init.server.luau.
- Verify ReplicatedStorage folder PhoneRemotes is present at runtime.

Close button visible but not closing:
- Ensure tag is ClosePhoneGUI (exact casing).
- Ensure button instance is under PlayerGui phone hierarchy.

Map opens but minimap is blank:
- Verify Workspace.MapFolder exists and has renderable children.
- Verify tagged MapGUI resolves to a ViewportFrame path.
- Verify map frame is visible when active app is map.

Conversation history not surviving rejoin:
- Verify DataStore access in Studio or live server and no DataStore errors in output.
