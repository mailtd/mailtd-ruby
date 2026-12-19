# frozen_string_literal: true

require "minitest/autorun"
require "socket"
require "mailtd"

# Exercise Net::HTTP over loopback, including the wire encoding and connection lifecycle.
class MailTdTest < Minitest::Test
  Request = Data.define(:method, :path, :headers, :body) do
    def json
      JSON.parse(body)
    end
  end

  def setup
    @responses = Queue.new
    @requests = Queue.new
    @server = TCPServer.new("127.0.0.1", 0)
    @base_url = "http://127.0.0.1:#{@server.addr[1]}/gateway"
    @client = MailTd::Client.new(token: "td_test", base_url: @base_url, timeout: 3)
    @worker = Thread.new { serve }
  end

  def teardown
    @server.close
    @worker.value
  end

  def reply(body = {}, status: 200, headers: {}, &handler)
    @responses << lambda do |request|
      response_for(handler ? handler.call(request) : body, status, headers)
    end
  end

  def response_for(body, status, headers)
    payload = body.is_a?(String) ? body : JSON.generate(body)
    fields = { "Content-Type" => "application/json", "Content-Length" => payload.bytesize,
               "Connection" => "close", "X-Request-Id" => "req-1" }.merge(headers)
    response = +"HTTP/1.1 #{status} Test\r\n"
    fields.each { |name, value| response << "#{name}: #{value}\r\n" }
    response.b << "\r\n" << payload.b
  end

  def received(method, path, token: "td_test")
    refute_empty @requests
    request = @requests.pop(true)
    assert_equal method, request.method
    assert_equal "/gateway/api/v2#{path}", request.path
    if token
      assert_equal "Bearer #{token}", request.headers["authorization"]
    else
      refute request.headers.key?("authorization")
    end
    assert_equal "mailtd-ruby/#{MailTd::VERSION}", request.headers["user-agent"]
    request
  end

  private

  def serve
    loop do
      socket = @server.accept
      begin
        method, path = socket.gets.split
        headers = {}
        while (line = socket.gets) && line != "\r\n"
          name, value = line.split(":", 2)
          headers[name.downcase] = value.strip
        end
        body = socket.read(headers.fetch("content-length", "0").to_i)
        request = Request.new(method, path, headers, body)
        @requests << request
        socket.write(@responses.pop(true).call(request)) unless @responses.empty?
      ensure
        socket.close
      end
    end
  rescue IOError, Errno::EBADF
    raise unless @server.closed?
  end
end
