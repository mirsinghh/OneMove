# OneMove push relay

Sends OneMove alerts and low-battery warnings to caregiver phones through **Huawei Push Kit**.
Notifications arrive even when OneMove is closed, the phone is locked or the caregiver is away from home.

```
patient phone --(alert)--> push relay --(Push Kit v3)--> Huawei --> caregiver phone (system notification)
```

The Huawei service-account key stays on the relay. The app only knows the relay address and a shared relay key.

## 1. AppGallery Connect (one time, team account)

1. Create a project and add the app with bundle name `com.hackatum.onemove`.
2. Enable **Push Kit** for the project.
3. Copy the app's **Client ID** (Project settings > General > App) into
   `entry/src/main/module.json5`, replacing `REPLACE_WITH_AGC_CLIENT_ID`.
4. Sign the app with a certificate registered in AppGallery Connect (DevEco Studio > Project Structure >
   Signing Configs > *Automatically generate signature* with the team Huawei account works for debug).
   Push tokens are only issued to apps signed this way.
5. Create a **service account key** (Project settings > Server SDK / API key > Service account) and download
   the JSON file. Keep it out of git: save it as `tools/push-relay/private.json` (ignored).

## 2. Run the relay

Needs Node.js 16+ (DevEco Studio ships one in `tools/node`).

```powershell
$env:HUAWEI_KEY_FILE = ".\private.json"
$env:RELAY_KEY = "choose-a-long-secret"
node server.js
```

- Without `HUAWEI_KEY_FILE` it runs in **dry-run** mode: requests are checked and logged, nothing is sent.
- `PUSH_CATEGORY` (default `MARKETING`) and `PUSH_TEST` (default `true`, sends as test messages) can be set.
  `MARKETING` is delivered quietly with daily limits. For real alerts, apply in AppGallery Connect for a
  stronger notification category and set it here.
- Health check: `GET /health`.

## 3. Connect the phones

1. **Caregiver phone:** open OneMove as caregiver monitor and pair with the patient phone (Caregiver link).
   Its push token is sent to the patient phone during pairing and stays saved there.
2. **Patient phone:** Caregiver > Push notifications: enter the relay address (for example
   `http://192.168.1.10:8787`) and the relay key, then press **Send test notification**.

From then on, every alert and the low-battery warnings (20 %, 10 %, 5 %) are pushed to the registered phones,
in addition to the live CareLink connection.

## Security notes

- The relay key stops other devices on the network from sending notifications through the relay.
- Use a reachable host with HTTPS for anything beyond a demo; the patient phone sends the relay key with every request.
- The relay never stores tokens or messages; it only logs one line per send.
