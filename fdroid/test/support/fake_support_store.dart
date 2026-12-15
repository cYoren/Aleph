import 'package:original_bible/core/purchase_platform.dart';

/// Store fake for the F-Droid build: there is no store plugin, so the store is
/// never available and no purchase can start.
class FakeSupportStore implements InAppPurchase {
  FakeSupportStore({this.available = false});

  final bool available;
  int buyCalls = 0;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream =>
      const Stream<List<PurchaseDetails>>.empty();

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> ids) async =>
      const ProductDetailsResponse(productDetails: <ProductDetails>[]);

  @override
  Future<bool> buyConsumable({
    required PurchaseParam purchaseParam,
    bool autoConsume = true,
  }) async {
    buyCalls++;
    return false;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {}
}
