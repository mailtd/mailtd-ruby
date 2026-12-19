# frozen_string_literal: true

module MailTd
  # Read just the representation needed for one private message.
  class PrivateMessage < Resource
    def initialize(transport, path)
      super(transport)
      @path = path
    end

    def get
      @http.get(@path)
    end

    def read_and_delete(delay: "0s")
      raise ArgumentError, "Missing deletion delay" if delay.to_s.strip.empty?

      @http.get(@path, params: { delete: delay })
    end

    def headers
      @http.get("#{@path}/headers")
    end

    def links
      @http.get("#{@path}/links")
    end

    def links_full
      @http.get("#{@path}/linksfull")
    end

    def smtp_log
      @http.get("#{@path}/smtplog")
    end

    def text
      @http.get("#{@path}/text", accept: "text/plain")
    end

    def text_plain
      @http.get("#{@path}/textplain", accept: "text/plain")
    end

    def text_html
      @http.get("#{@path}/texthtml", accept: "text/html")
    end

    def raw
      @http.get("#{@path}/raw", accept: "message/rfc822")
    end

    def attachments
      @http.get("#{@path}/attachments")
    end

    def download_attachment(id)
      @http.get("#{@path}/attachments/#{segment(id)}", accept: "*/*")
    end

    def delete
      @http.write(:delete, @path)
    end
  end
end
