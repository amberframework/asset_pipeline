require "./probe_support"
require "../web/support/api_card_native_controller"
require "../web/support/api_card_native_screen"

class APICardWebController
end

class APICardNativeApp < UI::App
  initial_route :home
  screen :home, APICardNativeController
  screen :empty, APICardNativeController
end

class APICardWebApp < UI::App
  screen :foo, web_controller: APICardWebController, web_path: "/foo"
  screen :api, web_controller: APICardWebController,
    web_actions: [{verb: :post, action: :create, path: "/api"}]
end

APICardNativeApp.bootstrap!
APICardWebApp.bootstrap!
