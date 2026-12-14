# The static pages in public/ (error pages and the offline page) are written
# from one template and Brand's colours, so they match the app without loading
# anything: they have to work offline, on old browsers and when Rails is down.
namespace :brand do
  desc "Write public/400, 404, 406-unsupported-browser, 422, 500 and offline.html"
  task static_pages: :environment do
    require "erb"
    template = ERB.new(Rails.root.join("lib/templates/static_page.html.erb").read, trim_mode: "-")
    wordmark = Rails.root.join("app/assets/images/brand/dura-wordmark.svg").read.strip
      .sub(/ role="img"/, "").sub(/ aria-label="[^"]*"/, "").sub("<svg ", '<svg aria-hidden="true" focusable="false" ')
    l = Brand::TOKENS.keys.index_with { |k| Brand.light(k) }
    d = Brand::TOKENS.keys.index_with { |k| Brand.dark(k) }
    accent_hover = Brand.mix_oklab(l["accent"], l["text"], 0.9)
    accent_hover_dark = Brand.mix_oklab(d["accent"], d["text"], 0.9)

    offline_extra = <<~HTML.strip
      <div class="panel">
        <h2>While you wait</h2>
        <p class="tip"><span>1</span>Keep the till slip. Record the spend when you are back online, and the envelope catches up.</p>
        <p class="tip"><span>2</span>Leave this page open. It reloads by itself when the connection comes back.</p>
      </div>
      <div class="panel" id="read" hidden>
        <h2>Guides on this phone</h2>
        <p>You read these before, so they open without a connection.</p>
        <ul id="read-list"></ul>
      </div>
    HTML
    offline_script = <<~HTML.strip
      <script>
        // Back online: go where you were going. Offline: list the guides the service worker kept.
        addEventListener("online", function () { location.reload() })
        if (window.caches && caches.keys) caches.keys().then(function (keys) {
          var key = keys.filter(function (k) { return k.indexOf("dura-pages-") === 0 })[0]
          if (!key) return
          caches.open(key).then(function (c) { return c.keys() }).then(function (reqs) {
            var list = document.getElementById("read-list"), seen = 0
            reqs.forEach(function (r) {
              var u = new URL(r.url); if (u.pathname.indexOf("/guides/") !== 0) return
              var slug = u.pathname.split("/").pop(), a = document.createElement("a"), li = document.createElement("li")
              a.href = u.pathname; a.textContent = slug.replace(/-/g, " ").replace(/^./, function (c) { return c.toUpperCase() })
              li.appendChild(a); list.appendChild(li); seen++
            })
            if (seen) document.getElementById("read").hidden = false
          })
        })
      </script>
    HTML

    pages = {
      "400" => { code: "400 · Bad request", title: "That request didn't come through",
                 body: [ "Something in the link or the form was garbled on the way. Go back and try again." ],
                 action: [ "Go to Dura", "/" ] },
      "404" => { code: "404 · Not found", title: "There's nothing at this address",
                 body: [ "The page may have moved, or the link has a typo in it. Check the address, or start again from your table." ],
                 action: [ "Go to your table", "/" ], link: [ "Read the guides", "/guides" ] },
      "406-unsupported-browser" => { code: "406 · Browser too old", title: "Your browser needs an update",
                 body: [ "Dura uses features this browser doesn't have yet, so it can't show your envelopes safely here.",
                         "On Android, update Chrome from the Play Store. On an iPhone, update iOS in Settings. Chrome, Safari, Firefox and Edge from the last two years all work." ],
                 action: [ "Update Chrome", "https://play.google.com/store/apps/details?id=com.android.chrome" ], link: [ "Read the guides", "/guides" ] },
      "422" => { code: "422 · Not saved", title: "That change wasn't saved",
                 body: [ "The page was open for a long time, or the form was sent twice. Refresh the page, check the numbers, and try again." ],
                 action: [ "Go to your table", "/" ] },
      "500" => { code: "500 · Server error", title: "Something went wrong on our side",
                 body: [ "This one isn't you. Try again in a minute; your table will be there." ],
                 action: [ "Try again", "" ], link: [ "Go to your table", "/" ] },
      "offline" => { code: "Offline", title: "You're offline",
                 body: [ "Dura needs a connection to show your table, so the balances you see are always the real ones. Your cash is still in its envelopes." ],
                 action: [ "Try again", "" ], link: [ "Read a guide", "/guides" ],
                 extra: offline_extra, script: offline_script }
    }
    pages.each do |name, page|
      html = template.result_with_hash(name:, page:, l:, d:, accent_hover:, accent_hover_dark:, wordmark:)
      Rails.public_path.join("#{name}.html").write(html.gsub(/^\s+$\n/, ""))
      puts "public/#{name}.html"
    end
  end
end
