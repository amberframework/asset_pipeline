require "./application"

server = HTTP::Server.new(Amber::Server.handler)
address = server.bind_tcp("127.0.0.1", 0)
STDOUT.print("http://127.0.0.1:#{address.port}/\n")
STDOUT.flush
server.listen
