import { describe, expect, it } from "vitest";
import { inspect } from "../src/icpCertificate.js";

// Invented TEST-ONLY certificates. Not shared cases: the libraries of other languages count a
// self-issued CA, or do not hold the root to its own pathLenConstraint.
const ROOT = [
  "-----BEGIN CERTIFICATE-----",
  "MIIBRDCB66ADAgECAgID6DAKBggqhkjOPQQDAjAZMRcwFQYDVQQDDA5URVNULU9O",
  "TFkgUm9vdDAeFw0yNTAxMDEwMDAwMDBaFw00NTAxMDEwMDAwMDBaMBkxFzAVBgNV",
  "BAMMDlRFU1QtT05MWSBSb290MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAErxq4",
  "A2nJPotzPvLj752Z/2IRPgxaqU8WOE1dhILOQ0fzRELv0eAE7CM27/dpAahVKnnq",
  "SW7/xkY9xrKFmtffS6MjMCEwDwYDVR0TAQH/BAUwAwEB/zAOBgNVHQ8BAf8EBAMC",
  "AQYwCgYIKoZIzj0EAwIDSAAwRQIhAPxrYvbsHxOKoBjAJOEONz1adbAzC9PQMp0a",
  "twqg/n3yAiBwJyhP14n5V0JbFrOrksL1cMqmWg1PnWJVhmDfFdLLKQ==",
  "-----END CERTIFICATE-----",
].join("\n");
/** The same root with pathLenConstraint 0. */
const ROOT_PATH_0 = [
  "-----BEGIN CERTIFICATE-----",
  "MIIBRjCB7qADAgECAgIEIjAKBggqhkjOPQQDAjAZMRcwFQYDVQQDDA5URVNULU9O",
  "TFkgUm9vdDAeFw0yNTAxMDEwMDAwMDBaFw00NTAxMDEwMDAwMDBaMBkxFzAVBgNV",
  "BAMMDlRFU1QtT05MWSBSb290MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAErxq4",
  "A2nJPotzPvLj752Z/2IRPgxaqU8WOE1dhILOQ0fzRELv0eAE7CM27/dpAahVKnnq",
  "SW7/xkY9xrKFmtffS6MmMCQwEgYDVR0TAQH/BAgwBgEB/wIBADAOBgNVHQ8BAf8E",
  "BAMCAQYwCgYIKoZIzj0EAwIDRwAwRAIgaDnaLldO+o1u6bRb7O20JulkHT4lMFXh",
  "SpI5DSRKe7kCIAoFUn+yndjem91s7Uhj2uM4ZzXd4srsosf3HqkTBuyQ",
  "-----END CERTIFICATE-----",
].join("\n");
const CA = [
  "-----BEGIN CERTIFICATE-----",
  "MIIBRTCB66ADAgECAgID6TAKBggqhkjOPQQDAjAZMRcwFQYDVQQDDA5URVNULU9O",
  "TFkgUm9vdDAeFw0yNTAxMDEwMDAwMDBaFw00NTAxMDEwMDAwMDBaMBkxFzAVBgNV",
  "BAMMDlRFU1QtT05MWSBDQSAxMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEmeNz",
  "qsfczSVIm+W8kqOEIYKHTkPXBjuqDmU19OPDDG9ECeWN+pAeEsb193Bf4ANldmJI",
  "DqHodq7bpYqnChS1YaMjMCEwDwYDVR0TAQH/BAUwAwEB/zAOBgNVHQ8BAf8EBAMC",
  "AQYwCgYIKoZIzj0EAwIDSQAwRgIhAOQqkxvtIahrrBe+8bBzDr2VPhKLWRsBlgds",
  "2rMOsnQaAiEAjyXr2Y1KVDXWyW905dGYn09UL0CDV2tT96xoQ5Mtd2c=",
  "-----END CERTIFICATE-----",
].join("\n");
const LEAF = [
  "-----BEGIN CERTIFICATE-----",
  "MIIBbDCCARKgAwIBAgICA/owCgYIKoZIzj0EAwIwGTEXMBUGA1UEAwwOVEVTVC1P",
  "TkxZIENBIDEwHhcNMjUwMTAxMDAwMDAwWhcNNDUwMTAxMDAwMDAwWjAbMRkwFwYD",
  "VQQDDBBURVNULU9OTFkgSG9sZGVyMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE",
  "dJt/mIi81fZ4cgiLXiGLBpSJX6YpFfSwuo20KIcVKpntYdeS1Iz4E0gkcDEPeeiC",
  "nr8/d4Dc78Jw+Lr6LnwlRaNIMEYwDgYDVR0PAQH/BAQDAgeAMDQGA1UdEQQtMCug",
  "KQYFYEwBAwGgIAweMDEwMTE5OTAxMjM0NTY3ODkwOTAwMDAwMDAwMDAwMAoGCCqG",
  "SM49BAMCA0gAMEUCIQCEUGa9/DcJBJEqFhe5otkXDnxiTm6zXg35HxlUYbmcmQIg",
  "cUBZ9fvKFvMq9tKjJmnIEG57wjh56TwW65N7qPu6jlY=",
  "-----END CERTIFICATE-----",
].join("\n");
const CA_PATH_0 = [
  "-----BEGIN CERTIFICATE-----",
  "MIIBTDCB86ADAgECAgID8DAKBggqhkjOPQQDAjAZMRcwFQYDVQQDDA5URVNULU9O",
  "TFkgUm9vdDAeFw0yNTAxMDEwMDAwMDBaFw00NTAxMDEwMDAwMDBaMB4xHDAaBgNV",
  "BAMME1RFU1QtT05MWSBDQSBwYXRoIDAwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNC",
  "AASZ43Oqx9zNJUib5bySo4QhgodOQ9cGO6oOZTX048MMb0QJ5Y36kB4SxvX3cF/g",
  "A2V2YkgOoeh2rtuliqcKFLVhoyYwJDASBgNVHRMBAf8ECDAGAQH/AgEAMA4GA1Ud",
  "DwEB/wQEAwIBBjAKBggqhkjOPQQDAgNIADBFAiEAzKf6N3hdD+sHZtuiq4iu3JeI",
  "ZVpXwckuJLJ6drmB2jMCIECrFmV95pTe1tbNpCX+L99SCFXaVFpxETl2BDu67mWH",
  "-----END CERTIFICATE-----",
].join("\n");
/** Same name as CA_PATH_0 and signed by it, with a key of its own. */
const CA_SELF_ISSUED = [
  "-----BEGIN CERTIFICATE-----",
  "MIIBTjCB9aADAgECAgIEIzAKBggqhkjOPQQDAjAeMRwwGgYDVQQDDBNURVNULU9O",
  "TFkgQ0EgcGF0aCAwMB4XDTI1MDEwMTAwMDAwMFoXDTQ1MDEwMTAwMDAwMFowHjEc",
  "MBoGA1UEAwwTVEVTVC1PTkxZIENBIHBhdGggMDBZMBMGByqGSM49AgEGCCqGSM49",
  "AwEHA0IABACNPkw8IuzkH6ZEYbRb+j3q3VudBwaJCqMq43xWcXB6pZsZQr35EN7p",
  "Ju6f8hJghBQH+wxlWkaRIpgkt7kgpkejIzAhMA8GA1UdEwEB/wQFMAMBAf8wDgYD",
  "VR0PAQH/BAQDAgEGMAoGCCqGSM49BAMCA0gAMEUCIAZkCw29/aMmoi7K3WPd2FvZ",
  "AM/fo1tVkYcdcEPURq3cAiEAyFbLOflPiO/vk5ls2ka/tbs8NHlaAa3uwaHYu8TC",
  "0hk=",
  "-----END CERTIFICATE-----",
].join("\n");
const LEAF_SELF_ISSUED = [
  "-----BEGIN CERTIFICATE-----",
  "MIIBcTCCARegAwIBAgICBLAwCgYIKoZIzj0EAwIwHjEcMBoGA1UEAwwTVEVTVC1P",
  "TkxZIENBIHBhdGggMDAeFw0yNTAxMDEwMDAwMDBaFw00NTAxMDEwMDAwMDBaMBsx",
  "GTAXBgNVBAMMEFRFU1QtT05MWSBIb2xkZXIwWTATBgcqhkjOPQIBBggqhkjOPQMB",
  "BwNCAAR0m3+YiLzV9nhyCIteIYsGlIlfpikV9LC6jbQohxUqme1h15LUjPgTSCRw",
  "MQ956IKevz93gNzvwnD4uvoufCVFo0gwRjAOBgNVHQ8BAf8EBAMCB4AwNAYDVR0R",
  "BC0wK6ApBgVgTAEDAaAgDB4wMTAxMTk5MDEyMzQ1Njc4OTA5MDAwMDAwMDAwMDAw",
  "CgYIKoZIzj0EAwIDSAAwRQIhAJzrzeN/Zdz0+7nMDMcTWUPamoKkY0ryFH8zoWhS",
  "58nIAiBnFU3fEJ1CzwI5rfVElzJyLgjCYG9pnXNfnnABPkftmA==",
  "-----END CERTIFICATE-----",
].join("\n");

describe("pathLenConstraint", () => {
  it("holds the root to it", async () => {
    const options = { intermediatesPem: [CA], now: "2026-06-01" };
    const free = await inspect(LEAF, { ...options, rootsPem: [ROOT] });
    expect(free.chainValid).toBe(true);
    const held = await inspect(LEAF, { ...options, rootsPem: [ROOT_PATH_0] });
    expect(held.failureReason).toBe("invalid_chain");
  });

  it("does not count a self-issued CA", async () => {
    const info = await inspect(LEAF_SELF_ISSUED, {
      intermediatesPem: [CA_SELF_ISSUED, CA_PATH_0],
      rootsPem: [ROOT],
      now: "2026-06-01",
    });
    expect(info.chainValid).toBe(true);
  });
});
