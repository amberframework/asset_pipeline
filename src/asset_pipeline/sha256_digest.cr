require "beryl/crypto/v1/secure_hash_with_256_bit_digest"

module AssetPipeline
  # The SHA-256 that fingerprints assets, computes Subresource Integrity
  # values and keys the page cache: Beryl's, written in Crystal, so an app
  # links no OpenSSL for it. It is a `::Digest` subclass and gives the same
  # bytes as Crystal's `Digest::SHA256`.
  alias SHA256Digest = ::Beryl::Crypto::V1::SHA256
end
