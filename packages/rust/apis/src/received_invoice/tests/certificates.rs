//! Every certificate, key and company here is invented, and made at each run.

use std::collections::HashMap;
use std::sync::LazyLock;

use aws_lc_rs::cipher::{AES_256, DecryptionContext, PaddedBlockEncryptingKey, UnboundCipherKey};
use aws_lc_rs::encoding::{AsDer as _, EcPrivateKeyRfc5915Der, Pkcs8V1Der, PublicKeyX509Der};
use aws_lc_rs::rand::{SystemRandom, fill};
use aws_lc_rs::rsa::KeySize;
use aws_lc_rs::signature::{ECDSA_P256_SHA256_ASN1_SIGNING, EcdsaKeyPair, KeyPair as _};
use aws_lc_rs::{pbkdf2, rsa};
use base64::Engine as _;
use base64::engine::general_purpose::STANDARD;

use super::support::CASES;

pub const COMPANY: &str = "EMPRESA INVENTADA:12ABC34501DE35";

const SEQUENCE: u8 = 0x30;
const SET: u8 = 0x31;
const INTEGER: u8 = 2;
const BITS: u8 = 3;
const OCTETS: u8 = 4;
const OID: u8 = 6;
const RSA: [u8; 9] = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 1, 1];
const VERSION_3: [u8; 5] = [0xa0, 3, 2, 1, 2];

/// One DER value.
fn der(tag: u8, parts: &[&[u8]]) -> Vec<u8> {
    let content = parts.concat();
    let size = content.len();
    let mut out = vec![tag];
    match size {
        0..=127 => out.push(u8::try_from(size).unwrap()),
        128..=255 => out.extend([0x81, u8::try_from(size).unwrap()]),
        _ => {
            out.push(0x82);
            out.extend(u16::try_from(size).unwrap().to_be_bytes());
        }
    }
    out.extend(content);
    out
}

pub fn random<const N: usize>() -> [u8; N] {
    let mut bytes = [0; N];
    fill(&mut bytes).unwrap();
    bytes
}

pub fn pem(kind: &str, der: &[u8]) -> String {
    let text = STANDARD.encode(der);
    let lines: Vec<&str> = text
        .as_bytes()
        .chunks(64)
        .map(|line| str::from_utf8(line).unwrap())
        .collect();
    format!(
        "-----BEGIN {kind}-----\n{}\n-----END {kind}-----\n",
        lines.join("\n")
    )
}

/// The key of a certificate: its PKCS 8, and its public half.
pub struct Key {
    pub pkcs8: Vec<u8>,
    public: Vec<u8>,
}

impl Key {
    pub fn new() -> Self {
        let pair = EcdsaKeyPair::generate(&ECDSA_P256_SHA256_ASN1_SIGNING).unwrap();
        let public: PublicKeyX509Der<'_> = pair.public_key().as_der().unwrap();
        Self {
            pkcs8: pair.to_pkcs8v1().unwrap().as_ref().to_vec(),
            public: public.as_ref().to_vec(),
        }
    }

    pub fn rsa() -> Self {
        let pair = rsa::KeyPair::generate(KeySize::Rsa2048).unwrap();
        let private: Pkcs8V1Der<'_> = pair.as_der().unwrap();
        let public: PublicKeyX509Der<'_> = pair.public_key().as_der().unwrap();
        Self {
            pkcs8: private.as_ref().to_vec(),
            public: public.as_ref().to_vec(),
        }
    }

    /// An RSA key of 1024 bits. The library makes none, so it has only a modulus and an exponent, both random: enough
    /// to be read and measured, and no key that signs.
    fn weak() -> Self {
        let [mut modulus, mut exponent] = [random::<128>(), random::<128>()];
        modulus[0] |= 0xc0;
        modulus[127] |= 1;
        exponent[0] = 1;
        exponent[127] |= 1;
        let number = |bytes: &[u8]| der(INTEGER, &[&[0], bytes]);
        let modulus = number(&modulus);
        let zero = der(INTEGER, &[&[0]]);
        let algorithm = der(SEQUENCE, &[&der(OID, &[&RSA]), &[5, 0]]);
        let private = [
            &zero,
            &modulus,
            &zero,
            &der(INTEGER, &[&exponent]),
            &zero,
            &zero,
            &zero,
            &zero,
            &zero,
        ];
        let private = der(SEQUENCE, &private.map(Vec::as_slice));
        let public = der(SEQUENCE, &[&modulus, &[INTEGER, 3, 1, 0, 1]]);
        Self {
            pkcs8: der(SEQUENCE, &[&zero, &algorithm, &der(OCTETS, &[&private])]),
            public: der(SEQUENCE, &[&algorithm, &der(BITS, &[&[0], &public])]),
        }
    }

    pub fn pem(&self) -> String {
        pem("PRIVATE KEY", &self.pkcs8)
    }

    /// The PEM of `openssl ecparam -genkey`.
    pub fn sec1_pem(&self) -> String {
        let pair = EcdsaKeyPair::from_pkcs8(&ECDSA_P256_SHA256_ASN1_SIGNING, &self.pkcs8).unwrap();
        let key: EcPrivateKeyRfc5915Der<'_> = pair.private_key().as_der().unwrap();
        pem("EC PRIVATE KEY", key.as_ref())
    }

    /// The PEM of `openssl genrsa -traditional`: what the PKCS 8 has in it.
    pub fn pkcs1_pem(&self) -> String {
        let head = der(INTEGER, &[&[0]]).len() + 15 + 4 + 4;
        pem("RSA PRIVATE KEY", &self.pkcs8[head..])
    }

    /// The PKCS 8 with the byte `skip` after the start of `of` changed.
    fn changed(&self, of: &[u8], skip: usize, change: u8) -> String {
        let mut bytes = self.pkcs8.clone();
        let found = bytes.windows(of.len()).position(|part| part == of);
        bytes[found.unwrap() + skip] ^= change;
        pem("PRIVATE KEY", &bytes)
    }

    /// Another private value, and the public one as it was.
    fn damaged_pem(&self) -> String {
        self.changed(&[OCTETS, 32], 2 + 31, 1)
    }

    /// The curve has the OID of P-256 with 9 in place of the last 7: no known one.
    fn bad_curve_pem(&self) -> String {
        self.changed(&[0x2a, 0x86, 0x48, 0xce, 0x3d, 3, 1, 7], 7, 7 ^ 9)
    }

    /// PKCS 8 with a password: PBES2 with PBKDF2 and AES-256-CBC (RFC 8018).
    fn encrypted_pem(&self) -> String {
        let (salt, mut key) = (random::<16>(), [0; 32]);
        let rounds = 2048.try_into().unwrap();
        pbkdf2::derive(
            pbkdf2::PBKDF2_HMAC_SHA256,
            rounds,
            &salt,
            b"invented",
            &mut key,
        );
        let key = UnboundCipherKey::new(&AES_256, &key).unwrap();
        let key = PaddedBlockEncryptingKey::cbc_pkcs7(key).unwrap();
        let mut data = self.pkcs8.clone();
        let DecryptionContext::Iv128(iv) = key.encrypt(&mut data).unwrap() else {
            panic!("no iv");
        };
        let iv: &[u8; 16] = iv.as_ref();
        let pkcs5 = |last| der(OID, &[&[0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 5, last]]);
        let hmac = der(OID, &[&[0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 2, 9]]);
        let aes = der(OID, &[&[0x60, 0x86, 0x48, 1, 0x65, 3, 4, 1, 42]]);
        let hmac = der(SEQUENCE, &[&hmac, &[5, 0]]);
        let salt = der(OCTETS, &[&salt]);
        let derivation = der(SEQUENCE, &[&salt, &[INTEGER, 2, 8, 0], &hmac]);
        let derivation = der(SEQUENCE, &[&pkcs5(12), &derivation]);
        let cipher = der(SEQUENCE, &[&aes, &der(OCTETS, &[iv])]);
        let scheme = der(SEQUENCE, &[&derivation, &cipher]);
        let algorithm = der(SEQUENCE, &[&pkcs5(13), &scheme]);
        let whole = der(SEQUENCE, &[&algorithm, &der(OCTETS, &[&data])]);
        pem("ENCRYPTED PRIVATE KEY", &whole)
    }
}

/// A certificate with its key.
pub struct Issued {
    name: String,
    pub der: Vec<u8>,
    pub key: Key,
}

impl Issued {
    /// A certificate, signed by itself with no issuer. A name that ends in `CA` is of an authority, and one that is an
    /// address is of a server.
    pub fn new(name: &str, key: Key, issuer: Option<&Self>) -> Self {
        let signature = der(
            SEQUENCE,
            &[&der(OID, &[&[0x2a, 0x86, 0x48, 0xce, 0x3d, 4, 3, 2]])],
        );
        let named = |name: &str| {
            let name = der(0x0c, &[name.as_bytes()]);
            let part = der(SEQUENCE, &[&der(OID, &[&[0x55, 4, 3]]), &name]);
            der(SEQUENCE, &[&der(SET, &[&part])])
        };
        let dates = der(
            SEQUENCE,
            &[
                &der(0x17, &[b"200101000000Z"]),
                &der(0x17, &[b"491231235959Z"]),
            ],
        );
        let extension = |last, value: &[u8]| {
            der(
                SEQUENCE,
                &[&der(OID, &[&[0x55, 0x1d, last]]), &der(OCTETS, &[value])],
            )
        };
        let address = name.parse::<std::net::Ipv4Addr>();
        let more = if name.ends_with("CA") {
            extension(19, &der(SEQUENCE, &[&[1, 1, 0xff]]))
        } else if let Ok(address) = address {
            extension(17, &der(SEQUENCE, &[&der(0x87, &[&address.octets()])]))
        } else {
            extension(19, &der(SEQUENCE, &[]))
        };
        let mut serial = random::<16>();
        serial[0] = 1;
        let body = der(
            SEQUENCE,
            &[
                &VERSION_3,
                &der(INTEGER, &[&serial]),
                &signature,
                &named(issuer.map_or(name, |issuer| &issuer.name)),
                &dates,
                &named(name),
                &key.public,
                &der(0xa3, &[&der(SEQUENCE, &[&more])]),
            ],
        );
        let signer = &issuer.map_or(&key, |issuer| &issuer.key).pkcs8;
        let signer = EcdsaKeyPair::from_pkcs8(&ECDSA_P256_SHA256_ASN1_SIGNING, signer).unwrap();
        let proof = signer.sign(&SystemRandom::new(), &body).unwrap();
        let proof = der(BITS, &[&[0], proof.as_ref()]);
        Self {
            name: name.to_owned(),
            der: der(SEQUENCE, &[&body, &signature, &proof]),
            key,
        }
    }

    pub fn pem(&self) -> String {
        pem("CERTIFICATE", &self.der)
    }

    /// The certificate with another byte at `at`.
    pub fn damaged(&self, at: usize) -> String {
        let mut bytes = self.der.clone();
        bytes[at] ^= 1;
        pem("CERTIFICATE", &bytes)
    }

    fn of_a_bad_version(&self) -> String {
        let mut bytes = self.der.clone();
        let at = bytes.windows(5).position(|part| part == VERSION_3).unwrap();
        bytes[at + 4] = 9;
        pem("CERTIFICATE", &bytes)
    }
}

/// The certificates of a run, and the PEM of each name of the cases.
pub struct Authority {
    pub root: Issued,
    pub middle: Issued,
    pub company: Issued,
    pub weak: Issued,
    pub server_root: Issued,
    pub server: Issued,
    pub pems: HashMap<String, String>,
}

pub static INVENTED: LazyLock<Authority> = LazyLock::new(|| {
    let root = Issued::new("Invented Company Root CA", Key::new(), None);
    let middle = Issued::new("Invented Company CA", Key::new(), Some(&root));
    let company = Issued::new(COMPANY, Key::new(), Some(&middle));
    let stranger = Issued::new("OUTRA EMPRESA INVENTADA", Key::new(), Some(&middle));
    let weak = Issued::new(COMPANY, Key::weak(), Some(&middle));
    let server_root = Issued::new("Invented Server CA", Key::new(), None);
    let server = Issued::new("127.0.0.1", Key::new(), Some(&server_root));
    let mut broken = middle.pem();
    let start = broken.find('\n').unwrap() + 1;
    broken.replace_range(start..start + 20, "AAAA");
    let made = [
        ("root", root.pem()),
        ("middle", middle.pem()),
        ("company", company.pem()),
        ("stranger", stranger.pem()),
        ("serverRoot", server_root.pem()),
        ("companyKey", company.key.pem()),
        ("damagedKey", company.key.damaged_pem()),
        ("badCurveKey", company.key.bad_curve_pem()),
        ("companyKeyEncrypted", company.key.encrypted_pem()),
        ("strangerKey", stranger.key.pem()),
        ("rsaKey", Key::rsa().pem()),
        ("weak", weak.pem()),
        ("weakKey", weak.key.pem()),
        ("brokenMiddle", broken),
        ("damaged", company.damaged(4)),
        ("badVersion", company.of_a_bad_version()),
    ];
    let texts = CASES["pemTexts"].as_object().unwrap().iter();
    let texts = texts.map(|(name, text)| (name.clone(), text.as_str().unwrap().to_owned()));
    Authority {
        pems: made
            .into_iter()
            .map(|(name, text)| (name.to_owned(), text))
            .chain(texts)
            .collect(),
        root,
        middle,
        company,
        weak,
        server_root,
        server,
    }
});
