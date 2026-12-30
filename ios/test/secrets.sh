#!/bin/sh
# secrets.sh DIR: do the certificates and keys in DIR hold, as OpenSSL reads them? The same questions as shared/src/jvmTest/kotlin/ChipTest.kt.
cd "$1" || exit 1; bad=0; is() { if [ "$2" = "$3" ] && [ -n "$2" ]; then echo "$1: good"; else echo "$1: BAD ($2 / $3)"; bad=1; fi; }
for k in root ca device anon_root anon_ca anon_dev; do openssl x509 -inform DER -in $k.der -out $k.pem || bad=1; done
is "the device's chain" "$(openssl verify -x509_strict -CAfile root.pem -untrusted ca.pem device.pem 2>&1)" "device.pem: OK"; is "the anonymous chain" "$(openssl verify -x509_strict -CAfile anon_root.pem -untrusted anon_ca.pem anon_dev.pem 2>&1)" "anon_dev.pem: OK"
is "a wrong root is refused" "$(openssl verify -CAfile anon_root.pem -untrusted ca.pem device.pem 2>&1 | grep -c OK)" 0
is "device.key" "$(openssl rsa -inform DER -in device.key -pubout 2>/dev/null)" "$(openssl x509 -in device.pem -noout -pubkey)"; is "device.key is sound" "$(openssl rsa -inform DER -in device.key -check -noout 2>&1 | grep -c 'key ok')" 1
for k in anon_ca anon_dev; do is $k.key "$(openssl ec -inform DER -in $k.key -pubout 2>/dev/null)" "$(openssl x509 -in $k.pem -noout -pubkey)"; done
for k in root ca device anon_root anon_ca anon_dev; do is "$k says what it is" "$(openssl x509 -in $k.pem -noout -subject | grep -c 'not a Huawei device')" 1; done
rm -f ./*.pem; [ $bad = 0 ] && echo GOOD || { echo BAD; exit 1; }
