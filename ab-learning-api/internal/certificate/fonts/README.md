# Certificate fonts

`ABCertSans-*.ttf` are a modified version of Sarabun Regular and Bold
(Cadson Demak, github.com/google/fonts `ofl/sarabun`), licensed under the SIL
Open Font License 1.1 (`OFL.txt`); renamed as the licence asks of modified
versions. The change: raised copies of the Thai tone marks at U+F713-U+F717,
because the PDF library has no OpenType positioning (see
`scripts/fonts/build_cert_font.py`, which rebuilds them).

Source files (SHA-256, imported 8 Dec 2026):
- Sarabun-Regular.ttf `226d4f368fbc0457990ddef2692679badfd2c1a4e89e5ac4d43c10ba7743b2f1`
- Sarabun-Bold.ttf `d38308ca27d067b9a1b79006337c1f9a66c29aa016d96a9d88d3801da7fa83b9`
