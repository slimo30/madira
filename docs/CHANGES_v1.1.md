# Madira v1.1: what changed

This document explains every change between version 1.0 (commit `87bf674`) and
version 1.1.

**Not changed:** the database structure, the API addresses, the main features and
the look of the app. The API only gained a few extra read-only fields, and two
addresses now need a login (see [Security](#3-security)).

| # | Area | Commit |
|---|---|---|
| 1 | Faster lists | `7ca806a` |
| 2 | Master/slave network | `159688d` |
| 3 | Security | `4d62de6` |
| 4 | Windows installer | `25be466` |
| 5 | Code cleanup | `8690fe8` |
| 6 | Automatic Windows build and tests | `99b5a8d` |
| 7 | Django version | `fa9e200` |

## 1. Faster lists

**Before:** the Outputs and Stock movements pages loaded many extra pages of data
only to match ids with names.
**Now:** the backend sends the names with each row.

| File | Change |
|---|---|
| `backend/madira/api/serializers/serializers_output.py` | New read-only fields `source_input_type`, `source_input_amount`, `source_input_client_name` |
| `backend/madira/api/serializers/serializers_stockmovment.py` | New read-only field `client_name` |
| `backend/madira/api/views/output_views.py` | Loads the client in the same database query |
| `frontend/madira/lib/models/output_model.dart`, `stock_movement_model.dart` | Read the new fields |
| `frontend/madira/lib/ui/screens/outputs_list_screen.dart` | Source column uses the new fields; the source filter searches on the server |
| `frontend/madira/lib/ui/screens/product_stock_movements_screen.dart` | Shows the client name from the row |

## 2. Master/slave network

| Before | Now |
|---|---|
| A slave could go straight to login without asking for the master IP | The "Enter Master IP" page is shown |
| After a restart, a slave used its own PC instead of the master | The saved master IP is used |
| Any text was accepted as an IP | The address is checked, and Madira must answer there |
| A slave that used to be a master could start its own backend | Only the master starts a backend |
| Closing the app on Windows ended every Python program | Only Madira's backend is ended |
| A backend left by a crash could block port 8000 | It is cleaned up at the next start |
| The master could show a virtual or VPN address | Real network cards are preferred |

| File | Change |
|---|---|
| `frontend/madira/lib/services/network_service.dart` | The only place that sets the API address; address check; choice of the master IP |
| `frontend/madira/lib/services/backend_service.dart` | Safe start, stop and cleanup of the backend |
| `frontend/madira/lib/main.dart` | Starts the backend on the master only; shows the IP page when needed |
| `frontend/madira/lib/ui/screens/slave_waiting_screen.dart` | Continues only when the master answers |
| `frontend/madira/lib/ui/screens/mode_selection_screen.dart` | Finishes the setup even if the screen was replaced |
| `frontend/madira/lib/services/auth_service.dart`, `providers/login_provider.dart` | Return to login when the server refuses the saved session |

## 3. Security

| File | Change |
|---|---|
| `backend/madira/api/views/backup_views.py` | Downloading the database backup needs a login |
| `backend/madira/madira/settings.py` | Login needed by default (also for the `/api/` address list); debug pages off; errors still go to the log |
| `backend/madira/madira/secret_key.py` (new) | Each installation creates its own secret key in `backend/.secret_key`, which is never put in git |
| `backend/madira/madira/urls.py` | The admin pages keep their style when debug is off |
| `backend/madira/api/views/auth_views.py` | A logged-out session stays blocked for 30 days, the full life of a token |
| `backend/madira/create_superuser.py` | Creates the admin user only if it does not exist; never resets a password |
| `frontend/madira/lib/core/storage/storage_service.dart`, `services/user_service.dart` | Token and password details are no longer logged |

Everyone has to log in once after the update, because the secret key is new.

For development, set `MADIRA_DEBUG=1` to turn the debug pages on.

## 4. Windows installer

File: `Installer_Output/madira_setup.iss`

- Closes Madira, then copies the database to
  `database_backups\<date>\db.sqlite3` **before** changing any file. If the copy
  fails, the installation is cancelled.
- No longer runs `makemigrations` on the customer's PC.
- Checks the database at the end and shows a message if something failed.
- Opens TCP port 8000 for the local network only, and removes the rule on uninstall.
- Does not ship databases, spreadsheets, SQL files or the secret key.
- The project folder can be given with `/DSourceRoot=...` (default `F:\madira`).

## 5. Code cleanup

About 7,000 lines of commented-out code were removed. Working code was not changed.

Five files that contained no working code were deleted: `app_mode_provider.dart`,
`backend_manager_service.dart`, `network_discovery_service.dart`,
`performance_monitor.dart` and `performance_overlay.dart`.

## 6. Automatic Windows build and tests

| File | Purpose |
|---|---|
| `.github/workflows/windows-installer.yml` | Builds the installer on a GitHub Windows machine and tests it |
| `frontend/madira/test/backend_service_test.dart` | Starts and stops a real backend |
| `frontend/madira/test/network_service_test.dart` | Checks the IP cleaning and the choice of network card |

The build runs when code is pushed to `main` or `windows-network-security`. The
installer is then in **Actions > the run > Artifacts > MaderaKitchen_Setup**.

## 7. Django version

`backend/madira/req.txt` now asks for Django 5.2. It was missing before, so a new
PC received Django 6.1, which the other packages do not support.

## Test results

Tested on a GitHub Windows machine (commit `fa9e200`), all passed:

- new installation, with the firewall rule
- backend start, stop and cleanup after a crash; other Python programs keep running
- update over an installation with data: data and admin password kept, backup readable
- the app opens

**Not tested yet:** using the pages by hand on Windows, two real PCs as master and
slave, and an update from a real v1.0 installation.

## How to update a PC from v1.0

1. Close Madira on all PCs.
2. Copy `C:\Program Files\Madera Kitchen Fabrication\backend\db.sqlite3` to a USB drive.
3. Make sure the main PC has internet and Python 3.
4. Run `MaderaKitchen_Setup_v1.1.exe` **without uninstalling** the old version. Keep
   the same folder and choose **Master**.
5. Log in and check the latest orders.
6. Install on the other PCs, choose **Slave** and type the main PC's IP.

If something goes wrong, do not uninstall. The copy made by the installer is in
`C:\Program Files\Madera Kitchen Fabrication\database_backups\`.
