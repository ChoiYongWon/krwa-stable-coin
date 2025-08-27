// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * PlatformStablecoin
 * - 플랫폼 전용 스테이블 코인(예: KRWA-PLT) 역할의 ERC20
 * - AccessControl로 MINTER_ROLE을 가진 주체만 mint 가능
 * - burn() 제공(ERC20Burnable) → 환급/정산 시 유통량 회수에 사용
 *
 * 배포 후 해야 할 일(중요):
 *  - MintController 컨트랙트 주소에 MINTER_ROLE 부여
 *      token.grantRole(token.MINTER_ROLE(), <MintControllerAddress>)
 */

import { ERC20 } from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import { ERC20Burnable } from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import { AccessControl } from "@openzeppelin/contracts/access/AccessControl.sol";

contract PlatformStablecoin is ERC20, ERC20Burnable, AccessControl {
    /// @notice 민트를 수행할 권한
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");

    constructor(string memory name_, string memory symbol_) ERC20(name_, symbol_) {
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
    }

    /// @notice 민터만 호출 가능, 토큰 발행
    function mint(address to, uint256 amount) external onlyRole(MINTER_ROLE) {
        _mint(to, amount);
    }

    // decimals()는 기본 18 (필요 시 override)
}
