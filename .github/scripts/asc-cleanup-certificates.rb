# Deletes development certificates that earlier CI runs created through the API
# ("Created via API"). Every signed run on a fresh runner makes a new one, and Apple
# caps how many an account may have. Distribution certificates and certificates made
# by hand (Xcode on a Mac) are never touched.
require "openssl"
require "json"
require "base64"
require "net/http"
require "uri"

key = OpenSSL::PKey::EC.new(ENV.fetch("ASC_KEY_P8"))
b64 = ->(s) { Base64.urlsafe_encode64(s, padding: false) }
now = Time.now.to_i
header = { alg: "ES256", kid: ENV.fetch("ASC_KEY_ID"), typ: "JWT" }
payload = { iss: ENV.fetch("ASC_ISSUER_ID"), iat: now, exp: now + 600, aud: "appstoreconnect-v1" }
input = "#{b64.call(header.to_json)}.#{b64.call(payload.to_json)}"
der = key.dsa_sign_asn1(OpenSSL::Digest::SHA256.digest(input))
rs = OpenSSL::ASN1.decode(der).value.map { |i| i.value.to_s(2).rjust(32, "\x00".b) }
jwt = "#{input}.#{b64.call(rs.join)}"

def call(method, url, jwt)
  uri = URI(url)
  req = (method == :delete ? Net::HTTP::Delete : Net::HTTP::Get).new(uri)
  req["Authorization"] = "Bearer #{jwt}"
  Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |h| h.request(req) }
end

res = call(:get, "https://api.appstoreconnect.apple.com/v1/certificates?limit=200", jwt)
abort "Listing certificates failed: HTTP #{res.code} #{res.body[0, 300]}" unless res.code == "200"
certs = JSON.parse(res.body)["data"]
puts "#{certs.size} certificates in the account"
deleted = 0
certs.each do |c|
  a = c["attributes"]
  label = "#{a['certificateType']} · #{a['name']} · expires #{a['expirationDate']}"
  mine = %w[DEVELOPMENT IOS_DEVELOPMENT].include?(a["certificateType"]) && a["name"].to_s.include?("Created via API")
  if mine
    d = call(:delete, "https://api.appstoreconnect.apple.com/v1/certificates/#{c['id']}", jwt)
    puts "deleted: #{label} (HTTP #{d.code})"
    deleted += 1 if d.code == "204"
  else
    puts "kept:    #{label}"
  end
end
puts "Deleted #{deleted} old CI development certificates"
