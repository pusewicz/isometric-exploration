# frozen_string_literal: true

require "digest"

def unpack_command(archive, url, target, tar_flags)
  return [WINDOWS_TAR, "-xf", archive, "-C", target, *tar_flags] if HOST_OS == :windows
  return ["unzip", "-q", archive, "-d", target] if url.end_with?(".zip")

  ["tar", "-xzf", archive, "-C", target, *tar_flags]
end

def install_archive(url, checksum, target, *tar_flags)
  return if File.directory?(target)

  archive = "#{target}.archive"
  staged = "#{target}.staged"
  mkdir_p File.dirname(target), verbose: false
  puts "Downloading #{url}"
  sh "curl", "--fail", "--silent", "--show-error", "--location", "--output", archive, url, verbose: false
  if Digest::SHA256.file(archive).hexdigest != checksum
    rm archive, verbose: false
    abort "The checksum of #{url} is wrong"
  end
  rm_rf staged, verbose: false
  mkdir_p staged, verbose: false
  sh(*unpack_command(archive, url, staged, tar_flags))
  mv staged, target, verbose: false
  rm archive, verbose: false
end
