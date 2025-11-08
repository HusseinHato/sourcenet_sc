// #[test_only]
// module data_marketplace::marketplace_tests {
//     use sui::test_scenario::{Self as ts, Scenario};
//     use sui::coin::{Self, Coin};
//     use sui::sui::SUI;
//     use sui::test_utils;
//     use data_marketplace::marketplace::{Self, Marketplace, DataListing, PurchaseRequest, PurchaseReceipt};

//     // Test addresses
//     const ADMIN: address = @0xAD;
//     const SELLER: address = @0xSELLER;
//     const BUYER: address = @0xBUYER;

//     // Test data
//     const PRICE: u64 = 1_000_000_000; // 1 SUI

//     #[test]
//     fun test_create_listing() {
//         let mut scenario = ts::begin(SELLER);
        
//         // Initialize marketplace
//         {
//             ts::next_tx(&mut scenario, ADMIN);
//             marketplace::init_for_testing(ts::ctx(&mut scenario));
//         };

//         // Create listing
//         {
//             ts::next_tx(&mut scenario, SELLER);
//             let walrus_blob = b"walrus_blob_123";
//             let data_hash = b"hash_of_data";
//             let metadata = b"{}";
            
//             marketplace::create_listing(
//                 walrus_blob,
//                 data_hash,
//                 PRICE,
//                 metadata,
//                 false, // not exclusive
//                 ts::ctx(&mut scenario)
//             );
//         };

//         // Verify listing exists
//         {
//             ts::next_tx(&mut scenario, SELLER);
//             let listing = ts::take_shared<DataListing>(&scenario);
            
//             assert!(marketplace::get_listing_price(&listing) == PRICE, 0);
//             assert!(marketplace::get_listing_owner(&listing) == SELLER, 1);
//             assert!(marketplace::is_listing_active(&listing), 2);
//             assert!(marketplace::get_total_purchases(&listing) == 0, 3);
            
//             ts::return_shared(listing);
//         };

//         ts::end(scenario);
//     }

//     #[test]
//     fun test_purchase_flow() {
//         let mut scenario = ts::begin(ADMIN);
        
//         // Initialize marketplace
//         {
//             marketplace::init_for_testing(ts::ctx(&mut scenario));
//         };

//         // Create listing
//         {
//             ts::next_tx(&mut scenario, SELLER);
//             marketplace::create_listing(
//                 b"walrus_blob_123",
//                 b"hash_of_data",
//                 PRICE,
//                 b"{}",
//                 false,
//                 ts::ctx(&mut scenario)
//             );
//         };

//         // Buyer creates purchase request
//         {
//             ts::next_tx(&mut scenario, BUYER);
//             let mut marketplace = ts::take_shared<Marketplace>(&scenario);
//             let listing = ts::take_shared<DataListing>(&scenario);
            
//             let payment = coin::mint_for_testing<SUI>(PRICE, ts::ctx(&mut scenario));
            
//             marketplace::create_purchase_request(
//                 &mut marketplace,
//                 &listing,
//                 payment,
//                 b"buyer_public_key_123",
//                 ts::ctx(&mut scenario)
//             );
            
//             ts::return_shared(marketplace);
//             ts::return_shared(listing);
//         };

//         // Seller fulfills purchase
//         {
//             ts::next_tx(&mut scenario, SELLER);
//             let mut marketplace = ts::take_shared<Marketplace>(&scenario);
//             let mut listing = ts::take_shared<DataListing>(&scenario);
//             let request = ts::take_from_sender<PurchaseRequest>(&scenario);
            
//             marketplace::fulfill_purchase(
//                 &mut marketplace,
//                 &mut listing,
//                 request,
//                 b"buyer_specific_walrus_blob_456",
//                 b"hash_of_data",
//                 ts::ctx(&mut scenario)
//             );
            
//             assert!(marketplace::get_total_purchases(&listing) == 1, 0);
            
//             ts::return_shared(marketplace);
//             ts::return_shared(listing);
//         };

//         // Verify buyer received receipt
//         {
//             ts::next_tx(&mut scenario, BUYER);
//             let receipt = ts::take_from_sender<PurchaseReceipt>(&scenario);
//             ts::return_to_sender(&scenario, receipt);
//         };

//         ts::end(scenario);
//     }

//     #[test]
//     fun test_exclusive_listing() {
//         let mut scenario = ts::begin(ADMIN);
        
//         // Initialize marketplace
//         {
//             marketplace::init_for_testing(ts::ctx(&mut scenario));
//         };

//         // Create exclusive listing
//         {
//             ts::next_tx(&mut scenario, SELLER);
//             marketplace::create_listing(
//                 b"exclusive_data",
//                 b"hash_exclusive",
//                 PRICE,
//                 b"{}",
//                 true, // exclusive
//                 ts::ctx(&mut scenario)
//             );
//         };

//         // First buyer purchases
//         {
//             ts::next_tx(&mut scenario, BUYER);
//             let mut marketplace = ts::take_shared<Marketplace>(&scenario);
//             let listing = ts::take_shared<DataListing>(&scenario);
            
//             let payment = coin::mint_for_testing<SUI>(PRICE, ts::ctx(&mut scenario));
            
//             marketplace::create_purchase_request(
//                 &mut marketplace,
//                 &listing,
//                 payment,
//                 b"buyer_key",
//                 ts::ctx(&mut scenario)
//             );
            
//             ts::return_shared(marketplace);
//             ts::return_shared(listing);
//         };

//         // Seller fulfills
//         {
//             ts::next_tx(&mut scenario, SELLER);
//             let mut marketplace = ts::take_shared<Marketplace>(&scenario);
//             let mut listing = ts::take_shared<DataListing>(&scenario);
//             let request = ts::take_from_sender<PurchaseRequest>(&scenario);
            
//             marketplace::fulfill_purchase(
//                 &mut marketplace,
//                 &mut listing,
//                 request,
//                 b"buyer_blob",
//                 b"hash_exclusive",
//                 ts::ctx(&mut scenario)
//             );
            
//             // Verify listing is now inactive (exclusive sold)
//             assert!(!marketplace::is_listing_active(&listing), 0);
            
//             ts::return_shared(marketplace);
//             ts::return_shared(listing);
//         };

//         ts::end(scenario);
//     }

//     #[test]
//     fun test_update_listing() {
//         let mut scenario = ts::begin(SELLER);
        
//         // Initialize and create listing
//         {
//             ts::next_tx(&mut scenario, ADMIN);
//             marketplace::init_for_testing(ts::ctx(&mut scenario));
//         };

//         {
//             ts::next_tx(&mut scenario, SELLER);
//             marketplace::create_listing(
//                 b"data",
//                 b"hash",
//                 PRICE,
//                 b"{}",
//                 false,
//                 ts::ctx(&mut scenario)
//             );
//         };

//         // Update listing
//         {
//             ts::next_tx(&mut scenario, SELLER);
//             let mut listing = ts::take_shared<DataListing>(&scenario);
            
//             let new_price = PRICE * 2;
//             marketplace::update_listing(
//                 &mut listing,
//                 new_price,
//                 false, // deactivate
//                 ts::ctx(&mut scenario)
//             );
            
//             assert!(marketplace::get_listing_price(&listing) == new_price, 0);
//             assert!(!marketplace::is_listing_active(&listing), 1);
            
//             ts::return_shared(listing);
//         };

//         ts::end(scenario);
//     }

//     #[test]
//     #[expected_failure(abort_code = marketplace::EInsufficientPayment)]
//     fun test_insufficient_payment() {
//         let mut scenario = ts::begin(ADMIN);
        
//         // Initialize marketplace
//         {
//             marketplace::init_for_testing(ts::ctx(&mut scenario));
//         };

//         // Create listing
//         {
//             ts::next_tx(&mut scenario, SELLER);
//             marketplace::create_listing(
//                 b"data",
//                 b"hash",
//                 PRICE,
//                 b"{}",
//                 false,
//                 ts::ctx(&mut scenario)
//             );
//         };

//         // Try to buy with insufficient payment
//         {
//             ts::next_tx(&mut scenario, BUYER);
//             let mut marketplace = ts::take_shared<Marketplace>(&scenario);
//             let listing = ts::take_shared<DataListing>(&scenario);
            
//             let insufficient_payment = coin::mint_for_testing<SUI>(PRICE / 2, ts::ctx(&mut scenario));
            
//             marketplace::create_purchase_request(
//                 &mut marketplace,
//                 &listing,
//                 insufficient_payment,
//                 b"buyer_key",
//                 ts::ctx(&mut scenario)
//             );
            
//             ts::return_shared(marketplace);
//             ts::return_shared(listing);
//         };

//         ts::end(scenario);
//     }

//     #[test]
//     #[expected_failure(abort_code = marketplace::ENotDataOwner)]
//     fun test_unauthorized_update() {
//         let mut scenario = ts::begin(SELLER);
        
//         // Initialize and create listing
//         {
//             ts::next_tx(&mut scenario, ADMIN);
//             marketplace::init_for_testing(ts::ctx(&mut scenario));
//         };

//         {
//             ts::next_tx(&mut scenario, SELLER);
//             marketplace::create_listing(
//                 b"data",
//                 b"hash",
//                 PRICE,
//                 b"{}",
//                 false,
//                 ts::ctx(&mut scenario)
//             );
//         };

//         // Try to update as non-owner
//         {
//             ts::next_tx(&mut scenario, BUYER); // Different address
//             let mut listing = ts::take_shared<DataListing>(&scenario);
            
//             marketplace::update_listing(
//                 &mut listing,
//                 PRICE * 2,
//                 true,
//                 ts::ctx(&mut scenario)
//             );
            
//             ts::return_shared(listing);
//         };

//         ts::end(scenario);
//     }
// }