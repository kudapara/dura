# AI providers: where Dura's AI requests are processed

Privacy-relevant. Legal cites this page in the CDPA s28/29 transfer letter
(POTRAZ) and the Privacy Notice. Change it only together with
`OpenRouterPrivacy::PROVIDERS` (`app/models/open_router_privacy.rb`);
`test/integration/open_router_privacy_test.rb` fails if a pinned host is
missing here.

## What every request carries

Dura sends every AI request through OpenRouter (openrouter.ai, US). Every
request body carries:

```
provider: {
  only:  [<pinned hosts for the model>],
  order: [<same list>],
  allow_fallbacks: false,
  data_collection: "deny"
}
```

- `data_collection: "deny"`: OpenRouter routes only to hosts that do not store
  or train on the data.
- `only` + `order` + `allow_fallbacks: false`: only the hosts below may serve
  the request. If none of them is up, the request fails: the coach shows its
  error message and the receipt scan asks for the lines by hand. It is never
  sent elsewhere.
- A model that is not in the list is refused before anything is sent.

`data_collection: "deny"` alone does not keep data out of other countries. On
29 Oct 2026, with `data_collection: "deny"`, Baidu (China) and SiliconFlow
(Singapore) both served live requests for `deepseek/deepseek-v4.1-flash`. That
is why the hosts are pinned.

## Pinned hosts (checked 29 Oct 2026)

Country = the provider's headquarters and declared datacenters from
OpenRouter's provider API (`GET https://openrouter.ai/api/v1/providers`). An
endpoint tag ending in `/us` is OpenRouter's US-region endpoint for that
provider. Every host below answered a live request with `data_collection:
"deny"` and `allow_fallbacks: false` on 29 Oct 2026.

### `deepseek/deepseek-v4.1-flash`: coach chat, weekly insight, receipt extract job

| Order | OpenRouter host | Provider | Country (HQ / datacenters) |
|---|---|---|---|
| 1 | `fireworks/us` | Fireworks AI | US / US-region endpoint |
| 2 | `coreweave` | CoreWeave | US / US |
| 3 | `inference-net/us` | Inference.net | US / US-region endpoint |
| 4 | `gmicloud` | GMI Cloud | US / US |

The model weights are DeepSeek's (open weights). DeepSeek (China) itself does
not receive the data: it is not in the list.

### `google/gemini-3.5-flash`: receipt reader (photos and forwarded receipt emails)

| Order | OpenRouter host | Provider | Country (HQ / datacenters) |
|---|---|---|---|
| 1 | `google-vertex/us` | Google Cloud Vertex AI | US / US region |

Google's global Vertex endpoint and Google AI Studio are not in the list
because they may process outside the US/EU. With one host, receipt reading
stops if Vertex US is down; the scan then asks for the lines by hand.

## Recipients for the transfer letter

- OpenRouter, Inc. (US): routes every request.
- For coach data: Fireworks AI, CoreWeave, Inference.net, GMI Cloud (all US).
- For receipt data: Google LLC (Vertex AI, US region).

## Adding or changing a model or host

1. `GET https://openrouter.ai/api/v1/models/<model id>/endpoints` for the
   candidates; `GET https://openrouter.ai/api/v1/providers` for each one's
   headquarters and datacenters. US/EU only.
2. Send one live request with `provider: { only: [<host>], data_collection:
   "deny", allow_fallbacks: false }` and check it succeeds.
3. Update `OpenRouterPrivacy::PROVIDERS` and this page in the same PR, and
   tell Legal before it ships (the transfer letter names the hosts).
