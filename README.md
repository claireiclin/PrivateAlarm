# Private Alarm — Encrypted Emergency Flagging

`PrivateAlarm.sol` evaluates encrypted telemetry (risk score + panic toggle) and emits a decryptable alarm flag so operators can act without exposing the raw data.

> **Stack**: Solidity ^0.8.24 · Zama FHEVM `@fhevm/solidity/lib/FHE.sol` · Relayer SDK `@zama-fhe/relayer-sdk` · Network: Sepolia

---

## Outline

- [Feature Snapshot](#-feature-snapshot)
- [Data Layout](#-data-layout)
- [Alert Lifecycle](#-alert-lifecycle)
- [Contract API](#-contract-api)
- [Setup Steps](#-setup-steps)
- [Frontend Guide](#-frontend-guide)
- [Repo Tree](#-repo-tree)
- [Security Considerations](#-security-considerations)
- [Testing Plan](#-testing-plan)
- [License](#-license)

---

## 🚨 Feature Snapshot

- **Encrypted signal intake** — users submit `score` (`euint16`) and `panic` (`euint8`) under encryption.
- **Private computation** — contract evaluates `(score ≥ minScore) OR (panic == 1)` entirely in FHE.
- **Instant sharing** — result handles are shared with the sender, owner, and made publicly decryptable by default.
- **Opt-in privacy** — administrators can revoke public visibility and grant targeted access.

---

## 🧱 Data Layout

```
Program {
  owner: address
  minScore: uint16
}

Signal {
  sender: address
  ts: uint64
  alarm: ebool
  set: bool
}
```

`nextId[programId]` sequences signals per program.

---

## 📡 Alert Lifecycle

1. **Configure** — set owner via `setProgramOwner` and threshold via `setThreshold`.
2. **Submit** — user encrypts telemetry and calls `submitSignal`.
3. **Broadcast** — contract stores the encrypted `alarm` flag, calls `makePubliclyDecryptable`, and emits `SignalSubmitted`.
4. **Consume** — dashboards fetch the handle from events or `resultHandle`, then decrypt via Relayer SDK.
5. **Optional gating** — owners or senders can grant access to specific parties using `grantResultAccess`.

---

## 🔌 Contract API

- `setProgramOwner(bytes32 programId, address newOwner)`
- `setThreshold(bytes32 programId, uint16 minScore)`
- `submitSignal(bytes32 programId, externalEuint16 extScore, externalEuint8 extPanic, bytes attestation)`
- `grantResultAccess(bytes32 programId, uint256 id, address to)`
- `makeResultPublic(bytes32 programId, uint256 id)`
- `resultHandle(bytes32 programId, uint256 id)`
- View helpers: `programOwner(programId)`, `threshold(programId)`

Events: `ProgramOwnerSet`, `ThresholdSet`, `SignalSubmitted`, `AccessGranted`, `ResultMadePublic`.

---

## 🛠 Setup Steps

```bash
npm install
npx hardhat compile
npx hardhat run scripts/deploy.ts --network sepolia
```

Propagate the deployed contract address to your alerting frontend (`VITE_PRIVATE_ALARM`).

---

## 🌐 Frontend Guide

- Normalise inputs:
  ```ts
  const scoreScaled = Math.min(Math.round(score * 100), 10_000);
  const panicFlag = panic ? 1 : 0;
  ```
- Encrypt and submit:
  ```ts
  const enc = await relayer.createEncryptedInput({
    types: ["euint16", "euint8"],
    values: [scoreScaled, panicFlag],
  });
  const { externalValues, proof } = await enc.toExternal();
  await contract.submitSignal(programId, externalValues[0], externalValues[1], proof);
  ```
- Decrypt result (public default):
  ```ts
  const [alarm] = await relayer.publicDecrypt([handle]);
  ```
- If you revoke public access, call `userDecrypt` instead with appropriate `user` and `contracts` parameters.

### Frontend shell

Start from `frontend/public/index.html` and retheme it as an alarm console. Swap the copy, wire the submit button to `submitSignal`, and reuse the result box for “Alarm triggered” status.

---

## 🗂 Repo Tree

```
.
├─ contracts/
│  └─ PrivateAlarm.sol
├─ scripts/
│  └─ deploy.ts
├─ abi/
│  └─ PrivateAlarm.json
├─ hardhat.config.ts
└─ package.json
```

---

## 🔒 Security Considerations

- Inputs are clamped: score ≤ `10_000`; panic ∈ `{0,1}`.
- Owner key controls threshold and optional access revocations—consider multisig for mission-critical deployments.
- Public decrypt is convenient for monitoring but exposes the boolean to everyone; adjust if confidentiality is required.
- Contract ensures handles exist (`set == true`) before granting access.

---

## ✅ Testing Plan

- [ ] Submit a high score with panic=0 → decrypted flag is `true`.
- [ ] Submit panic=1 with low score → decrypted flag still `true`.
- [ ] Submit below threshold with panic=0 → decrypted flag is `false`.
- [ ] Attempt `grantResultAccess` from unauthorised address → expect revert.

---

## 📜 License

MIT — see `LICENSE`.
