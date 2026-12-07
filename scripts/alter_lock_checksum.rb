#!/usr/bin/ruby
# Changes the last hex digit of one shard's checksum in a shard.lock, so CI can
# prove that `shards-alpha install --frozen` refuses a lock whose checksum does
# not match the source it fetches.
#
#   /usr/bin/ruby scripts/alter_lock_checksum.rb PATH/TO/shard.lock SHARD_NAME

lock_path, shard_name = ARGV
abort "usage: alter_lock_checksum.rb PATH/TO/shard.lock SHARD_NAME" unless lock_path && shard_name

lock = File.read(lock_path)
entry_pattern = /^  #{Regexp.escape(shard_name)}:\n(?:    .*\n)*?    checksum: sha256-v2:\h{63}\K\h/
altered = lock.sub(entry_pattern) { |digit| digit == "0" ? "1" : "0" }
abort "no sha256-v2 checksum for #{shard_name} in #{lock_path}" if altered == lock

File.write(lock_path, altered)
puts "altered the #{shard_name} checksum in #{lock_path}"
