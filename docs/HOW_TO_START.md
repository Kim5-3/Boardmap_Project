# How to start BoardMap (after closing VS Code)

You need **2 terminals**: one for the backend, one for the Flutter app.
The commands below are for the **Git Bash** terminal inside VS Code (your default).

## 0. Open the project

1. Open VS Code → **File › Open Folder** → `C:\Users\MyPc\Documents\Boardmap`.
2. Open a terminal: **Terminal › New Terminal** (or `` Ctrl+` ``).

PostgreSQL starts by itself with Windows, so you don't need to start it.
To check it: `powershell -Command "Get-Service postgresql-x64-18"` should say **Running**.

## 1. Terminal 1: start the backend

Pick **one** of these. Never run both; they use the same port.

**A. Web app on this laptop only** (most days):

```bash
cd ~/Documents/Boardmap/Backend
./.venv/Scripts/python.exe -m uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
```

**B. Phone app too** (Android APK on the same Wi-Fi or hotspot):

```bash
cd ~/Documents/Boardmap/Backend
powershell -ExecutionPolicy Bypass -File ./start_lan.ps1
```

Wait for `Application startup complete`. Check it in Chrome: <http://127.0.0.1:8000/health>
should show `{"status":"ok"}`. The API docs are at <http://127.0.0.1:8000/docs>.

Leave this terminal open. Closing it stops the backend.

## 2. Terminal 2: start the Flutter app

Click **+** in the terminal panel to open a second terminal, then:

```bash
cd ~/Documents/Boardmap/Frontend/boardmap_project
flutter run -d chrome --web-port=5000
```

The first start takes 1–2 minutes. Chrome opens BoardMap by itself.

Keys in this terminal while the app runs:

| Key | Does |
| --- | --- |
| `r` | Hot reload: applies code changes and keeps the current screen |
| `R` | Hot restart: restarts the app (use after bigger changes or errors) |
| `q` | Quit the app |

## 3. Phone (Android)

1. Start the backend with option **B** above.
2. Connect the phone to the **same Wi-Fi** as the laptop (or to the laptop's hotspot).
3. Open the BoardMap app. It finds the server by itself.
4. If it says *server not found*: tap **⚙ Settings › Scan QR code** and scan the code shown in the
   `start_lan.ps1` window, or at <http://localhost:8000/connect>.

## 4. Stop everything

- Flutter terminal: press `q`.
- Backend terminal: press `Ctrl+C`.
- PostgreSQL keeps running in the background. That is fine.

## 5. If something doesn't work

| Problem | Fix |
| --- | --- |
| `address already in use` / port 8000 busy | An old backend is still running. Close the old terminal, or run `netstat -ano \| findstr :8000` in PowerShell and stop that PID in Task Manager. |
| App banner says **Server offline** | The backend isn't running. Start it (step 1), then tap **Retry**. |
| `Could not reach the BoardMap API ... CORS` | Start Flutter with `--web-port=5000` exactly as above. |
| Phone says **server not found** | The backend was started with option A (`127.0.0.1`). Stop it and use option B. |
| `There is not enough space on the disk` | Drive C: is full. Run `flutter clean` in `Frontend/boardmap_project` and free space. |
| Flutter says packages are missing | Run `flutter pub get` in `Frontend/boardmap_project`. |
| Backend says a module is missing | Run `./.venv/Scripts/python.exe -m pip install -r requirements.txt` in `Backend`. |
| Database error after pulling new code | Run `./.venv/Scripts/python.exe -m alembic upgrade head` in `Backend`. |
| Old version of the screen after a change | Press `R` in the Flutter terminal. Refreshing Chrome is not enough. |

## 6. Run the tests (optional)

```bash
cd ~/Documents/Boardmap/Backend && ./.venv/Scripts/python.exe -m pytest -q
cd ~/Documents/Boardmap/Frontend/boardmap_project && flutter test
```

Expect `47 passed` and `All tests passed!`.
