// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * RedemptionVault (환급 Vault, PoC)
 * - 플랫폼이 환급을 요청하면 Vault에 스테이블 코인을 "락(lock)"한다
 * - 운영자는 오프체인 원화 지급 완료 후 burnLocked로 유통량을 줄인다(소각)
 *
 * 실제 운영에서는:
 *  - 여러 건의 락 잔액 관리(맵핑) + 부분 환급, 수수료, 컷오프 처리 등이 필요
 *  - 여기서는 개념 검증(PoC)을 위해 간단화
 */

import { AccessControl } from "@openzeppelin/contracts/access/AccessControl.sol";
import { PlatformStablecoin } from "./PlatformStablecoin.sol";

contract RedemptionVault is AccessControl {
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");

    PlatformStablecoin public immutable token;

    event Locked(address indexed from, uint256 amount);
    event Burned(uint256 amount);

    constructor(address token_) {
        require(token_ != address(0), "token=0");
        token = PlatformStablecoin(token_);
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(OPERATOR_ROLE, msg.sender);
    }

    /// @notice 플랫폼이 먼저 token.approve(vault, amount) 한 뒤 lock 호출
    function lock(uint256 amount) external {
        require(amount > 0, "amount=0");
        bool ok = token.transferFrom(msg.sender, address(this), amount);
        require(ok, "transferFrom failed");
        emit Locked(msg.sender, amount);
    }

    /// @notice 오프체인 KRW 지급 완료 후 Vault 보유분을 소각(유통량 회수)
    function burnLocked(uint256 amount) external onlyRole(OPERATOR_ROLE) {
        token.burn(amount); // msg.sender(=vault) 보유분 소각
        emit Burned(amount);
    }
}
