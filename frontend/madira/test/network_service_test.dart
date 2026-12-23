import 'package:flutter_test/flutter_test.dart';
import 'package:madira/services/network_service.dart';

void main() {
  test('cleans the typed master address', () {
    const clean = NetworkService.normalizeMasterAddress;
    expect(clean(' 192.168.1.10 '), '192.168.1.10');
    expect(clean('http://192.168.1.10:8000/api/'), '192.168.1.10');
    expect(clean('PC-BUREAU'), 'PC-BUREAU');
    for (final wrong in ['', 'a b', '192.168.1', '999.1.1.1']) {
      expect(clean(wrong), null, reason: wrong);
    }
  });

  test('prefers a real network card over virtual ones', () {
    int rank(String name, String ip) =>
        NetworkService.lanAddressRank(name, ip)!;
    final real = rank('Ethernet', '10.0.0.5');
    expect(real < rank('vEthernet (WSL)', '172.20.0.1'), true);
    expect(real < rank('Ethernet 2', '192.168.56.1'), true);
    expect(real < rank('VMware Network Adapter VMnet8', '192.168.80.1'), true);
    expect(NetworkService.lanAddressRank('Ethernet', '169.254.1.1'), null);
  });
}
