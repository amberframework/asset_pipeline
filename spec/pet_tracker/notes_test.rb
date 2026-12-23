# Exercise the exported page's own edit handler in the same headless browser
# used for the public view captures.
require "tmpdir"
require "open3"

page = File.read(ARGV.fetch(0))
exercise = <<~'HTML'
  <script>
  const notes = document.querySelector('[data-ap-grapheme-limit]');
  const count = notes.parentElement.querySelector('[data-ap-legend] span');
  const edge = 'é'.repeat(198) + 'e\u0301'.repeat(201) + '👩🏽‍⚕️';
  const edit = text => {
    notes.innerText = text;
    notes.dispatchEvent(new InputEvent('input', { bubbles: true }));
    return notes.innerText === edge && count.textContent === '400 / 400';
  };
  if (edit(edge) && edit(edge + '🐈')) document.body.dataset.passed = "yes";
  </script>
HTML
Dir.mktmpdir do |dir|
  path = File.join(dir, "notes.html")
  File.write(path, page.sub("</body>") { exercise + "</body>" })
  output, errors, status = Open3.capture3(ENV.fetch("CHROME", "google-chrome"), "--headless", "--disable-gpu",
    "--user-data-dir=#{dir}/profile", "--no-first-run", "--disable-background-networking", "--dump-dom", "file://#{path}")
  abort "Headless Chrome failed (#{status}): #{errors}" unless status.success?
  abort "Expected exactly 400 graphemes after typing 400 and 401" unless output.include?('data-passed="yes"')
  puts "PASS Notes preserve 400 graphemes and clip the 401st"
end
