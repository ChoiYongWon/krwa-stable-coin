// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * YieldVault (수익권 반환 Vault)
 * - 플랫폼이 수익 청구 시 NFT를 Vault로 전송하여 "락" 상태로 만든다
 * - 운영자는 오프체인 원화 지급을 완료한 뒤 settleAndReturn으로 온체인 상태를 반영하고 NFT를 원주인에게 돌려준다
 */

import { IERC721Receiver } from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import { AccessControl } from "@openzeppelin/contracts/access/AccessControl.sol";
import { YieldNFT } from "./YieldNFT.sol";

contract YieldVault is IERC721Receiver, AccessControl {
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");

    YieldNFT public immutable nft;

    /// @notice 잠금된 tokenId의 원소유자 추적
    mapping(uint256 => address) public originalOwner;

    event Locked(uint256 indexed tokenId, address indexed owner);
    event SettledAndReturned(uint256 indexed tokenId, address indexed to, uint256 upToIndex);

    constructor(address nft_) {
        require(nft_ != address(0), "nft=0");
        nft = YieldNFT(nft_);
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(OPERATOR_ROLE, msg.sender);
    }

    /// @notice NFT가 Vault로 전송될 때 호출되는 훅(자동 잠금)
    function onERC721Received(address, address from, uint256 tokenId, bytes calldata) external override returns (bytes4) {
        require(msg.sender == address(nft), "only target nft");
        originalOwner[tokenId] = from;
        emit Locked(tokenId, from);
        return this.onERC721Received.selector;
    }

    /**
     * @notice 오프체인 지급 완료 후 정산반영 + NFT 반환
     * @param tokenId 청구된 NFT ID
     * @param upToIndex 반영할 지수(보통 현재 yieldIndex)
     */
    function settleAndReturn(uint256 tokenId, uint256 upToIndex) external onlyRole(OPERATOR_ROLE) {
        address to = originalOwner[tokenId];
        require(to != address(0), "not locked");
        nft.settleClaim(tokenId, upToIndex);
        delete originalOwner[tokenId];
        nft.safeTransferFrom(address(this), to, tokenId);
        emit SettledAndReturned(tokenId, to, upToIndex);
    }
}
