LIDOM Plugin for Omarchy
========================

Overview
--------

OmaLidom is an Omarchy shell plugin that displays live scores, results, and standings for the Dominican Winter League (LIDOM). The plugin fetches data from the MLB Stats API (statsapi.mlb.com) and renders it in the bar widget and a popup panel.

The plugin is identified as "OmaLidom" and is configured to appear in the right section of the bar by default.

Installation
------------

1. Copy the plugin files to the Omarchy plugins directory:

   cp -r OmaLidom ~/.config/omarchy/plugins/

2. Restart or reload the Omarchy shell:

   omarchy-shell shell reloadPlugins

3. The LIDOM icon will appear in the bar (right section by default).

Configuration
-------------

The plugin can be configured via shell.json. Edit the configuration entry:

{
  "id": "OmaLidom",
  "autoRefresh": true,
  "refreshMinutes": 5,
  "favoriteTeam": ""
}

Available settings:
- favoriteTeam: Pin a team in the bar pill and popup (options: AGU, ESC, EST, GIG, LIC, TOR)
- autoRefresh: Enable periodic background refresh (true/false)
- refreshMinutes: Refresh interval in minutes (1-60, default 5)

Bar Widget
----------

The bar icon displays:
- "󰡒" when a live game is active
- "󰡒" when no game is in the current window

Tooltip (mouse over icon):
- When a live game is active: shows pitcher, batter, and base occupancy
- When no live game: shows the next scheduled game and probable pitchers

Popup Panel
-----------

Click the bar icon to open the popup with three tabs:

1. Games (default)
   - Live games (if any)
   - Today's games (upcoming and finished)
   - Recent results and upcoming games grouped by date

2. Standings
   - Current league standings
   - Team statistics (wins, losses, PCT, GB, streak)
   - Favorite team pinning

3. Roster
   - Select a team (AGU, ESC, EST, GIG, LIC, TOR)
   - View pitching staff (sorted by name)
   - View position players (sorted by name)
   - Jersey number and position displayed

Data Sources
------------

The plugin fetches data from:
- https://statsapi.mlb.com/api/v1/schedule (with hydrate=linescore,team,venue,probablePitcher)
- https://statsapi.mlb.com/api/v1/teams/{id}/roster?season={year}&rosterType=active

The data is sanitized before display to prevent markup injection in tooltips and notifications.

License
-------

GPL v2 - GNU General Public License version 2

This program is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 2 of the License, or
(at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with this program.  If not, see <https://www.gnu.org/licenses/>.