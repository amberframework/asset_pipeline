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
  const hint = () => getComputedStyle(notes, '::before').content;
  const empty = notes.innerText === '' && count.textContent === '0 / 400' && notes.getAttribute('aria-label') === 'Notes' &&
    notes.getAttribute('aria-placeholder') === 'Add care notes' && hint() === '"Add care notes"';
  notes.focus();
  window.getSelection().collapse(notes, notes.childNodes.length);
  const type = text => document.execCommand('insertText', false, text);
  type('é');
  const first = notes.innerText === 'é' && count.textContent === '1 / 400' && hint() === 'none';
  for (const {segment} of new Intl.Segmenter().segment(edge.slice(1))) type(segment);
  const full = () => notes.innerText === edge && count.textContent === '400 / 400';
  const reachedLimit = full();
  if (type('🐈') && empty && first && reachedLimit && full()) document.body.dataset.passed = "yes";
  </script>
HTML
Dir.mktmpdir do |dir|
  path = File.join(dir, "notes.html")
  File.write(path, page.sub("</body>") { exercise + "</body>" })
  output, errors, status = Open3.capture3(ENV.fetch("CHROME", "google-chrome"), "--headless", "--disable-gpu",
    "--user-data-dir=#{dir}/profile", "--no-first-run", "--disable-background-networking", "--dump-dom", "file://#{path}")
  abort "Headless Chrome failed (#{status}): #{errors}" unless status.success?
  abort "Expected an empty notes hint, then 1, 400 and 400 graphemes" unless output.include?('data-passed="yes"')
  puts "PASS Notes preserve 400 graphemes and clip the 401st"
end
