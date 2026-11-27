# Bundled curl (hg633-gecikme-haritasi)

`usr/libexec/gecikme-haritasi/curl.bin` is curl 8.23.0 (MIT), linked
statically against the same mbedTLS (Apache-2.0) and nghttp2 (MIT) prefix that
`hg633-software-fetch` uses (see `docs/BUILD.md`). It replaces the
unaudited prebuilt curl of the community package.

    ./configure --host=arm-linux-gnueabi --prefix=$PREFIX --enable-static --disable-shared \
      --with-mbedtls=$PREFIX --with-nghttp2=$PREFIX --disable-threaded-resolver \
      --disable-manual --disable-docs --with-ca-bundle=/etc/ssl/certs/ca-certificates.crt \
      --without-zlib --without-brotli --without-zstd --without-libpsl --without-libidn2 \
      --without-libssh --without-libssh2 --without-librtmp --without-gssapi \
      --disable-ftp --disable-file --disable-telnet --disable-tftp --disable-dict \
      --disable-gopher --disable-imap --disable-pop3 --disable-smtp --disable-rtsp \
      --disable-smb --disable-mqtt --disable-ldap --disable-ldaps
    make && arm-linux-gnueabi-strip src/curl

The wrapper `usr/libexec/gecikme-haritasi/curl` sets `CURL_CA_BUNDLE` to the
DoH CA bundle (`/usr/share/hg633-doh/ca-certificates.crt`) and waits for
entropy first. Packaged binary SHA-256: `af6f01f0b7c60311ed6dd02eab89dc33cd65745522fc605c8d4bb0e5e5e51f91`.
