(defpackage :clide/tests/base/server-calls
  (:use :cl :5am)
  (:import-from :bordeaux-threads-2
                #:join-thread)
  (:import-from :clide/tests/suite
                #:base-suite)
  (:import-from :usocket
                #:socket-close)
  (:import-from :clide/base/jsonrpc
                #:read-message
                #:write-message
                #:make-object
                #:make-response
                #:make-error-response
                #:jsonrpc-error
                #:jsonrpc-error-code
                #:jsonrpc-error-message)
  (:import-from :clide/base/server
                #:make-server
                #:request-client
                #:+client-unavailable+
                #:+client-timeout+
                #:start-server
                #:stop-server)
  (:import-from :clide/tests/harness/server
                #:token
                #:connect
                #:request
                #:call
                #:initialize
                #:in-thread
                #:with-test-client)
  (:documentation "Requests the server makes of the client."))

(in-package :clide/tests/base/server-calls)


;;; Code:

(in-suite base-suite)

(test request-client-asks-the-client-and-returns-its-result
  "The client gets a request with an id, and the result it answers with
is what the call returns."
  (with-test-client (server stream)
    (let ((thread (in-thread
                   (lambda ()
                     (request-client server "ui/message"
                                     (make-object "text" "hello"))))))
      (let ((message (read-message stream)))
        (is (equal "ui/message" (gethash "method" message)))
        (is (equal "hello" (gethash "text" (gethash "params" message))))
        (write-message stream (make-response (gethash "id" message)
                                             (make-object "done" t))))
      (let ((outcome (join-thread thread)))
        (is (eq :ok (first outcome)))
        (is (eq t (gethash "done" (second outcome))))))))

(test request-client-raises-what-the-client-answers-with-an-error
  "An error reply is raised with its code and message."
  (with-test-client (server stream)
    (let ((thread (in-thread
                   (lambda () (request-client server "editor/insert"
                                              (make-object "text" "x"))))))
      (let ((message (read-message stream)))
        (write-message stream (make-error-response (gethash "id" message)
                                                   -32010 "No editor.")))
      (let ((outcome (join-thread thread)))
        (is (eq :error (first outcome)))
        (is (eql -32010 (jsonrpc-error-code (second outcome))))
        (is (equal "No editor." (jsonrpc-error-message (second outcome))))))))

(test request-client-times-out-and-drops-the-late-reply
  "A client that does not answer in time raises +CLIENT-TIMEOUT+; its
reply, when it comes, harms nothing."
  (with-test-client (server stream)
    (let ((thread (in-thread
                   (lambda () (request-client server "ui/input" nil
                                              :timeout 0.3)))))
      (let ((message (read-message stream)))
        (let ((outcome (join-thread thread)))
          (is (eq :error (first outcome)))
          (is (eql +client-timeout+ (jsonrpc-error-code (second outcome)))))
        (write-message stream (make-response (gethash "id" message) "late")))
      (is (equal "pong"
                 (progn (write-message stream
                                       (make-object "jsonrpc" "2.0" "id" 9
                                                    "method" "ping"))
                        (gethash "result" (read-message stream))))))))

(test request-client-needs-a-client
  "With no client connected the call raises +CLIENT-UNAVAILABLE+."
  (let ((server (make-server :token (token))))
    (handler-case (request-client server "ui/message" nil)
      (jsonrpc-error (condition)
        (is (eql +client-unavailable+ (jsonrpc-error-code condition))))
      (:no-error (&rest values)
        (declare (ignore values))
        (fail "No error was raised.")))))

(test request-client-fails-when-the-client-goes-away
  "A call that waits for a client that closes is answered at once with
+CLIENT-UNAVAILABLE+, not at its timeout."
  (let* ((server (make-server :token (token)))
         (port (start-server server)))
    (unwind-protect
         (multiple-value-bind (socket stream) (connect port)
           (initialize stream (token))
           (sleep 0.2)
           (let* ((start (get-internal-real-time))
                  (thread (in-thread
                           (lambda () (request-client server "ui/input" nil
                                                      :timeout 20)))))
             (read-message stream)
             (socket-close socket)
             (let ((outcome (join-thread thread)))
               (is (eq :error (first outcome)))
               (is (eql +client-unavailable+
                        (jsonrpc-error-code (second outcome))))
               (is (< (/ (- (get-internal-real-time) start)
                         internal-time-units-per-second)
                      10)))))
      (stop-server server))))
