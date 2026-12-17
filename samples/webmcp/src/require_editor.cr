# Restricts the loopback demo to the editor session started by the page.
class RequireEditor < Amber::Pipe::Base
  # Checks the envelope before CSRF can read any parameters.
  def call(context : HTTP::Server::Context) : Nil
    request = context.request
    context.response.headers["Cache-Control"] = "no-store"
    if request.hostname != "127.0.0.1"
      context.halt!(403)
    elsif request.request_line_method == "POST"
      if context.session["editor"]? != "demo"
        context.halt!(401)
      elsif request.query || request.headers["Content-Type"]? != "application/json"
        context.halt!(400)
      else
        call_next(context)
      end
    else
      call_next(context)
    end
  rescue JSON::ParseException
    # Amber can reject malformed JSON during CSRF's parameter lookup.
    context.halt!(400)
  end
end
