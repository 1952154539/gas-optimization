// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC721} from "../lib/openzeppelin-contracts/contracts/token/ERC721/IERC721.sol";
import {IERC721Receiver} from "../lib/openzeppelin-contracts/contracts/token/ERC721/IERC721Receiver.sol";
import {IERC20Receiver} from "./IERC20Receiver.sol";

interface IERC20Transfer {
    function transferFrom(address, address, uint256) external returns (bool);
    function transfer(address, uint256) external returns (bool);
}

contract NFTMarketOptimized is IERC20Receiver, IERC721Receiver {
    IERC20Transfer public immutable paymentToken;

    // 优化1: 重新排列 struct 字段顺序，利用存储打包
    // price(32 bytes) 独占 slot 0
    // seller(20 bytes) + active(1 byte) 打包在 slot 1
    // 从 3 个存储槽减少到 2 个，每次上架节省 ~20000 gas
    struct Listing {
        uint256 price;
        address seller;
        bool active;
    }

    // nftContract => tokenId => Listing
    mapping(address => mapping(uint256 => Listing)) public listings;

    event Listed(address indexed nftContract, uint256 indexed tokenId, address indexed seller, uint256 price);
    event Purchased(address indexed nftContract, uint256 indexed tokenId, address buyer, uint256 price, string method);
    event Cancelled(address indexed nftContract, uint256 indexed tokenId, address seller);

    error NotOwner();
    error NotListed();
    error AlreadyListed();
    error WrongPrice();
    error OnlyPaymentToken();
    error TransferFailed();

    constructor(address _paymentToken) {
        paymentToken = IERC20Transfer(_paymentToken);
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }

    /// @notice 上架 NFT 到市场（NFT 转入市场托管）
    function list(address nftContract, uint256 tokenId, uint256 price) external {
        if (price == 0) revert WrongPrice();
        if (IERC721(nftContract).ownerOf(tokenId) != msg.sender) revert NotOwner();
        if (listings[nftContract][tokenId].active) revert AlreadyListed();

        // 卖家将 NFT 转入市场合约托管
        IERC721(nftContract).safeTransferFrom(msg.sender, address(this), tokenId);

        listings[nftContract][tokenId] = Listing({price: price, seller: msg.sender, active: true});
        emit Listed(nftContract, tokenId, msg.sender, price);
    }

    /// @notice 取消上架（NFT 归还卖家）
    function cancelListing(address nftContract, uint256 tokenId) external {
        Listing memory listing = listings[nftContract][tokenId];
        if (!listing.active) revert NotListed();
        if (listing.seller != msg.sender) revert NotOwner();

        delete listings[nftContract][tokenId];
        IERC721(nftContract).safeTransferFrom(address(this), msg.sender, tokenId);
        emit Cancelled(nftContract, tokenId, msg.sender);
    }

    /// @notice 方式1：直接购买（先 approve Token 给市场，再调用此函数）
    function buyNFT(address nftContract, uint256 tokenId) external {
        Listing memory listing = listings[nftContract][tokenId];
        if (!listing.active) revert NotListed();

        delete listings[nftContract][tokenId];

        // 从买家转 Token 给卖家
        if (!paymentToken.transferFrom(msg.sender, listing.seller, listing.price)) revert TransferFailed();

        // 从市场转 NFT 给买家
        IERC721(nftContract).safeTransferFrom(address(this), msg.sender, tokenId);

        emit Purchased(nftContract, tokenId, msg.sender, listing.price, "buyNFT");
    }

    /// @notice 方式2：通过 transferWithData 回调购买
    /// @dev 用户调用 myToken.transferWithData(marketAddr, price, abi.encode(nftContract, tokenId))
    function tokensReceived(address from, uint256 amount, bytes calldata data) external {
        if (msg.sender != address(paymentToken)) revert OnlyPaymentToken();
        if (data.length == 0) revert WrongPrice();

        (address nftContract, uint256 tokenId) = abi.decode(data, (address, uint256));

        Listing memory listing = listings[nftContract][tokenId];
        if (!listing.active) revert NotListed();
        if (listing.price != amount) revert WrongPrice();

        delete listings[nftContract][tokenId];

        // 将 Token 转给卖家
        if (!paymentToken.transfer(listing.seller, amount)) revert TransferFailed();

        // 将 NFT 从市场转给买家
        IERC721(nftContract).safeTransferFrom(address(this), from, tokenId);

        emit Purchased(nftContract, tokenId, from, amount, "tokensReceived");
    }
}
