// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * YieldNFT
 * - "입금액에 대한 채권 이자 수익 청구 권리"를 담는 수익권 NFT
 * - 누적 지수(yieldIndex, 1e27 스케일)로 이자를 계산
 *   claimable = principalKRW * (yieldIndex - claimedIndex) / 1e27
 * - 수익 정산은 오프체인 송금이 완료된 뒤 Vault가 settleClaim으로 온체인 반영
 *
 * 운용:
 *  - OPERATOR가 주기적으로 yieldIndex를 업데이트(오라클 역할)
 *  - 발행: mintTo(to, principalKRW, org)
 *  - 정산: YieldVault에서 settleClaim(tokenId, upToIndex) 호출
 */

import { ERC721 } from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import { AccessControl } from "@openzeppelin/contracts/access/AccessControl.sol";

contract YieldNFT is ERC721, AccessControl {
    /// @notice 오라클/발행 등 운영권한
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");


    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC721, AccessControl)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }
    
    /// @dev 1e27 스케일(지수 계산용)
    uint256 public constant RAY = 1e27;

    /// @notice 수익권 Lot 정보
    struct Lot {
        uint256 principalKRW;   // 원금(테스트에선 18dec 단위 가정)
        uint256 issueIndex;     // 발행 시점 지수(참고)
        uint256 claimedIndex;   // 마지막 청구 반영 지수
        address org;            // 소유 조직(회계 구분)
    }

    /// @notice tokenId → Lot
    mapping(uint256 => Lot) public lots;

    /// @notice 누적 이자 지수(비감소)
    uint256 public yieldIndex;

    /// @notice 수익권 반환 Vault 주소 (정산 전용)
    address public yieldVault;

    uint256 private _idSeq;

    event IndexUpdated(uint256 newIndex);
    event YieldVaultChanged(address indexed oldVault, address indexed newVault);
    event Minted(uint256 indexed tokenId, address indexed to, uint256 principalKRW, uint256 indexAtIssue);
    event Claimed(uint256 indexed tokenId, uint256 paidKRW, uint256 upToIndex);

    constructor() ERC721("YieldNFT", "Y-NFT") {
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(OPERATOR_ROLE, msg.sender);
        yieldIndex = RAY; // 초기 1.0
    }

    /// @notice 정산 전용 Vault 설정(관리자)
    function setYieldVault(address v) external onlyRole(DEFAULT_ADMIN_ROLE) {
        emit YieldVaultChanged(yieldVault, v);
        yieldVault = v;
    }

    /// @notice 지수 업데이트(일 1회 등, 비감소)
    function updateIndex(uint256 newIndex) external onlyRole(OPERATOR_ROLE) {
        require(newIndex >= yieldIndex, "non-decreasing");
        yieldIndex = newIndex;
        emit IndexUpdated(newIndex);
    }

    /// @notice 수익권 NFT 발행(입금 확정 시점에 발행)
    function mintTo(address to, uint256 principalKRW, address org) external onlyRole(OPERATOR_ROLE) returns (uint256 tokenId) {
        require(to != address(0), "to=0");
        require(principalKRW > 0, "principal=0");
        tokenId = ++_idSeq;
        _safeMint(to, tokenId);
        lots[tokenId] = Lot({
            principalKRW: principalKRW,
            issueIndex: yieldIndex,
            claimedIndex: yieldIndex, // 발행 직후엔 아직 이자 미발생
            org: org
        });
        emit Minted(tokenId, to, principalKRW, yieldIndex);
    }

    /// @notice 현재 청구 가능액(오프체인 미리보기와 동일 컨셉)
    function claimableKRW(uint256 tokenId) public view returns (uint256) {
        Lot memory L = lots[tokenId];
        if (yieldIndex <= L.claimedIndex) return 0;
        uint256 delta = yieldIndex - L.claimedIndex;
        return L.principalKRW * delta / RAY;
    }

    /// @notice 정산 반영(오프체인 지급 완료 후 Vault에서만 호출)
    function settleClaim(uint256 tokenId, uint256 upToIndex) external {
        require(msg.sender == yieldVault, "only vault");
        require(upToIndex <= yieldIndex, "invalid index");
        Lot storage L = lots[tokenId];
        require(upToIndex > L.claimedIndex, "nothing to claim");

        uint256 paid = L.principalKRW * (upToIndex - L.claimedIndex) / RAY;
        L.claimedIndex = upToIndex;

        emit Claimed(tokenId, paid, upToIndex);
    }
}
