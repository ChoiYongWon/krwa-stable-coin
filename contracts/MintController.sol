// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * MintController
 * - "재단 서명(EIP-712)"을 검증하여 플랫폼이 직접 온체인 민트할 수 있게 해주는 컨트롤러
 * - 재단이 EIP-712로 서명한 "민트 허가서(MintAuth)"를 검증하고, 허용 한도(limit) 내에서만 mint 수행
 * - org(플랫폼) 지갑이 스스로 mint를 호출해야 함 (msg.sender == a.org)
 * - 한도 누적(consumed[org][nonce])을 추적하여 초과 민트 방지
 *
 * 배포/세팅 순서:
 *  1) PlatformStablecoin 배포
 *  2) MintController 배포(토큰 주소, foundationSigner 설정)
 *  3) PlatformStablecoin.grantRole(MINTER_ROLE, MintControllerAddress)
 *  4) 재단(foundationSigner)이 EIP-712으로 MintAuth에 서명 → 플랫폼이 mintWithAuthorization 호출
 */

import { EIP712 } from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import { ECDSA } from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import { AccessControl } from "@openzeppelin/contracts/access/AccessControl.sol";
import { PlatformStablecoin } from "./PlatformStablecoin.sol";

contract MintController is EIP712, AccessControl {
    using ECDSA for bytes32;

    /// @notice 운영/관리용 롤(옵션)
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");

    /// @dev EIP-712 타입해시 (민트 허가서 구조)
    /// MintAuth(address token,address org,uint256 limit,uint256 nonce,uint256 expiry)
    bytes32 public constant MINTAUTH_TYPEHASH =
        keccak256("MintAuth(address token,address org,uint256 limit,uint256 nonce,uint256 expiry)");

    /// @notice 민트 대상 토큰(KRWA-PLT 등)
    PlatformStablecoin public immutable token;

    /// @notice 재단 서명자 주소(민트 허가서 서명 주체)
    address public foundationSigner;

    /// @notice org(플랫폼)별 nonce마다 누적 사용량 추적
    mapping(address => mapping(uint256 => uint256)) public consumed;

    event Minted(address indexed org, address indexed to, uint256 amount, uint256 nonce, uint256 consumedSoFar, uint256 limit);
    event FoundationSignerChanged(address indexed oldSigner, address indexed newSigner);

    /// @notice 오프체인에서 구성해 전달할 민트 허가서 구조체
    struct MintAuth {
        address token;   // 발행할 토큰 주소(PlatformStablecoin)
        address org;     // 허가 대상(플랫폼) 주소 (호출자와 동일해야 함)
        uint256 limit;   // 허용 총 한도
        uint256 nonce;   // 허가서 식별용(재사용 방지/멱등)
        uint256 expiry;  // 만료 시각(Unix)
    }

    constructor(address token_, address foundationSigner_)
        EIP712("MintController", "1")
    {
        require(token_ != address(0), "token=0");
        require(foundationSigner_ != address(0), "signer=0");
        token = PlatformStablecoin(token_);
        foundationSigner = foundationSigner_;
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(OPERATOR_ROLE, msg.sender);
    }

    /// @notice 재단 서명자 변경(관리자)
    function setFoundationSigner(address newSigner) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(newSigner != address(0), "signer=0");
        emit FoundationSignerChanged(foundationSigner, newSigner);
        foundationSigner = newSigner;
    }

    /// @notice EIP-712 도메인 분리자 확인용(디버깅)
    function domainSeparator() external view returns (bytes32) {
        return _domainSeparatorV4();
    }

    /// @dev MintAuth를 EIP-712 digest로 해시
    function _hashMintAuth(MintAuth calldata a) internal view returns (bytes32) {
        return _hashTypedDataV4(
            keccak256(abi.encode(
                MINTAUTH_TYPEHASH,
                a.token,
                a.org,
                a.limit,
                a.nonce,
                a.expiry
            ))
        );
    }

    /**
     * @notice 플랫폼(org) 지갑이 직접 호출하여 민트 수행
     * @param to 수령 주소
     * @param amount 민트할 수량
     * @param a 재단이 서명한 MintAuth(구조체)
     * @param signature 재단의 EIP-712 서명
     *
     * 검증:
     *  - caller == a.org
     *  - a.token == token
     *  - now <= a.expiry
     *  - EIP-712 서명 검증 (foundationSigner)
     *  - consumed[a.org][a.nonce] + amount <= a.limit
     * 성공 시:
     *  - consumed 갱신 후 token.mint 실행
     */
    function mintWithAuthorization(
        address to,
        uint256 amount,
        MintAuth calldata a,
        bytes calldata signature
    ) external {
        require(msg.sender == a.org, "caller!=org");
        require(a.token == address(token), "wrong token");
        require(block.timestamp <= a.expiry, "expired");
        require(amount > 0, "amount=0");

        // 재단 서명 검증
        bytes32 digest = _hashMintAuth(a);
        address signer = ECDSA.recover(digest, signature);
        require(signer == foundationSigner, "bad signature");

        // 한도 체크/갱신
        uint256 used = consumed[a.org][a.nonce];
        require(used + amount <= a.limit, "exceeds limit");
        consumed[a.org][a.nonce] = used + amount;

        // 민트
        token.mint(to, amount);

        emit Minted(a.org, to, amount, a.nonce, used + amount, a.limit);
    }
}
