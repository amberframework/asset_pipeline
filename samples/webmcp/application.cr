require "./src/controllers/story_controller"
require "./src/require_editor"

Amber::Server.configure do |settings|
  settings.params.max_document_body_bytes = 64

  pipeline :web do
    plug Amber::Pipe::Session.new
    plug RequireEditor.new
    plug Amber::Pipe::CSRF.new
  end

  routes :web do
    get "/", StoryController, :index
    post "/stories/find", StoryController, :find
    post "/stories/preview", StoryController, :preview
  end
end

Amber::Server.handler.prepare_pipelines
