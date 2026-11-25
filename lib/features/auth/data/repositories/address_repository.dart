import '../models/address_model.dart';

/// Contract for address data access.
abstract class AddressRepository {
  Future<List<AddressModel>> getAddresses(String userId);
  Future<AddressModel> getAddress(String addressId);
  Future<AddressModel> createAddress(AddressModel address);
  Future<AddressModel> updateAddress(AddressModel address);
  Future<void> deleteAddress(String addressId);
  Future<void> setDefaultAddress(String userId, String addressId);
}
