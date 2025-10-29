// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {
    FHE, ebool, euint8, euint16,
    externalEuint8, externalEuint16
} from "@fhevm/solidity/lib/FHE.sol";
import { SepoliaConfig } from "@fhevm/solidity/config/ZamaConfig.sol";

/// @title Private Alarm Signal — приватная проверка тревожного сигнала
/// @notice Отправитель шифрует score (euint16) и panic (0/1); контракт решает alarm=(score>=minScore) || (panic==1).
contract PrivateAlarm is SepoliaConfig {
    using FHE for *;

    struct Program {
        address owner;
        uint16  minScore;  // порог (например, 700 => 7.00 баллов)
    }

    struct Signal {
        address sender;
        uint64  ts;
        ebool   alarm;     // приватный результат
        bool    set;
    }

    mapping(bytes32 => Program) private programs;                 // programId => Program
    mapping(bytes32 => uint256) public nextId;                    // programId => next signal id
    mapping(bytes32 => mapping(uint256 => Signal)) public signals;// programId => id => Signal

    // Events
    event ProgramOwnerSet(bytes32 indexed programId, address indexed owner);
    event ThresholdSet(bytes32 indexed programId, uint16 minScore);
    event SignalSubmitted(bytes32 indexed programId, uint256 indexed id, bytes32 alarmHandle);
    event AccessGranted(bytes32 indexed programId, uint256 indexed id, address indexed to);
    event ResultMadePublic(bytes32 indexed programId, uint256 indexed id);

    // --- Admin ---
    function setProgramOwner(bytes32 programId, address newOwner) external {
        address cur = programs[programId].owner;
        if (cur != address(0)) require(msg.sender == cur, "not owner");
        programs[programId].owner = newOwner;
        emit ProgramOwnerSet(programId, newOwner);
    }

    function setThreshold(bytes32 programId, uint16 minScore) external {
        require(msg.sender == programs[programId].owner, "not owner");
        require(minScore > 0, "bad threshold");
        programs[programId].minScore = minScore;
        emit ThresholdSet(programId, minScore);
    }

    // --- Submit encrypted signal (result becomes public by default) ---
    function submitSignal(
        bytes32 programId,
        externalEuint16 extScore,
        externalEuint8  extPanic,
        bytes calldata  attestation
    ) external returns (uint256 id) {
        Program storage p = programs[programId];
        require(p.owner != address(0) && p.minScore > 0, "program not configured");

        // импорт внешних шифров
        euint16 score = FHE.fromExternal(extScore, attestation);
        euint8  panic = FHE.fromExternal(extPanic, attestation);

        // клэмпы диапазонов
        score = FHE.min(score, FHE.asEuint16(10_000)); // 0..100.00
        panic = FHE.min(FHE.max(panic, FHE.asEuint8(0)), FHE.asEuint8(1)); // 0/1

        // вычисление: alarm = (score>=minScore) || (panic==1)
        ebool okScore = FHE.ge(score, p.minScore);
        ebool okPanic = FHE.eq(panic, FHE.asEuint8(1));
        ebool alarm   = FHE.or(okScore, okPanic);

        // сохранить
        id = nextId[programId]++;
        Signal storage s = signals[programId][id];
        s.sender = msg.sender;
        s.ts     = uint64(block.timestamp);
        s.alarm  = alarm;
        s.set    = true;

        // доступы: контракту, владельцу программы, отправителю — и сделать публичным
        FHE.allowThis(s.alarm);
        if (p.owner != address(0)) FHE.allow(s.alarm, p.owner);
        FHE.allow(s.alarm, msg.sender);
        FHE.makePubliclyDecryptable(s.alarm);

        emit SignalSubmitted(programId, id, FHE.toBytes32(s.alarm));
    }

    // --- Optional access management (если нужен приватный режим) ---
    function grantResultAccess(bytes32 programId, uint256 id, address to) external {
        Program storage p = programs[programId];
        Signal storage s  = signals[programId][id];
        require(s.set, "no signal");
        require(to != address(0), "bad addr");
        require(msg.sender == p.owner || msg.sender == s.sender, "not allowed");
        FHE.allow(s.alarm, to);
        emit AccessGranted(programId, id, to);
    }

    function makeResultPublic(bytes32 programId, uint256 id) external {
        Program storage p = programs[programId];
        require(msg.sender == p.owner, "not owner");
        FHE.makePubliclyDecryptable(signals[programId][id].alarm);
        emit ResultMadePublic(programId, id);
    }

    // --- Getters ---
    function resultHandle(bytes32 programId, uint256 id) external view returns (bytes32) {
        require(signals[programId][id].set, "no signal");
        return FHE.toBytes32(signals[programId][id].alarm);
    }

    function programOwner(bytes32 programId) external view returns (address) { return programs[programId].owner; }
    function threshold(bytes32 programId) external view returns (uint16) { return programs[programId].minScore; }
}
