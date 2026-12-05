(defpackage :clide/tests/base/server
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:base-suite)
  (:import-from :usocket
                #:socket-close)
  (:import-from :clide/base/jsonrpc
                #:read-message
                #:write-message
                #:make-object)
  (:import-from :clide/base/server
                #:make-server
                #:register-method
                #:broadcast
                #:start-server
                #:stop-server)
  (:import-from :clide/extension/hooks
                #:event)
  (:import-from :clide/tests/harness/server
                #:token
                #:connect
                #:request
                #:call
                #:initialize
                #:error-code)
  (:documentation "The JSON-RPC server."))

(in-package :clide/tests/base/server)


;;; Code:

(in-suite base-suite)

(defun make-test-server ()
  "Return a started server with ping and a slow method registered, and
its port as the second value."
  (let ((server (make-server :token (token))))
    (register-method server "ping" (lambda (params)
                                     (declare (ignore params))
                                     "pong"))
    (register-method server "slow" (lambda (params)
                                     (declare (ignore params))
                                     (sleep 1)
                                     "slow-done"))
    (register-method server "emit"
                     (lambda (params)
                       (declare (ignore params))
                       (broadcast server "event" (make-object "n" 1))
                       "emitted"))
    (values server (start-server server))))

(defmacro with-test-server ((port) &body body)
  "Run BODY with PORT bound to a running test server, then stop it."
  (let ((server (gensym "SERVER")))
    `(multiple-value-bind (,server ,port) (make-test-server)
       (unwind-protect (progn ,@body)
         (stop-server ,server)))))

(test ping-round-trip
  "initialize with the token, then ping returns pong."
  (with-test-server (port)
    (multiple-value-bind (socket stream) (connect port)
      (unwind-protect
           (progn
             (is (null (error-code (initialize stream (token)))))
             (is (string= "pong" (gethash "result"
                                          (call stream 2 "ping")))))
        (socket-close socket)))))

(test wrong-token-rejected
  "A wrong token gets +UNAUTHORIZED+ and the connection closes."
  (with-test-server (port)
    (multiple-value-bind (socket stream) (connect port)
      (unwind-protect
           (progn
             (is (= -32001 (error-code (initialize stream "wrong"))))
             (is (eq :eof (read-message stream))))
        (socket-close socket)))))

(test first-message-must-initialize
  "Any other first method is rejected."
  (with-test-server (port)
    (multiple-value-bind (socket stream) (connect port)
      (unwind-protect
           (progn
             (is (= -32001 (error-code (call stream 1 "ping"))))
             (is (eq :eof (read-message stream))))
        (socket-close socket)))))

(test unknown-method
  "An unknown method returns +METHOD-NOT-FOUND+."
  (with-test-server (port)
    (multiple-value-bind (socket stream) (connect port)
      (unwind-protect
           (progn
             (initialize stream (token))
             (is (= -32601 (error-code (call stream 2 "nope")))))
        (socket-close socket)))))

(test concurrent-clients
  "Two clients are served at the same time."
  (with-test-server (port)
    (multiple-value-bind (socket-a stream-a) (connect port)
      (multiple-value-bind (socket-b stream-b) (connect port)
        (unwind-protect
             (progn
               (initialize stream-a (token))
               (initialize stream-b (token))
               (write-message stream-a (request 2 "slow"))
               (let* ((start (get-internal-real-time))
                      (reply (call stream-b 2 "ping"))
                      (elapsed (/ (- (get-internal-real-time) start)
                                  internal-time-units-per-second)))
                 (is (string= "pong" (gethash "result" reply)))
                 (is (< elapsed 0.5)))
               (is (string= "slow-done"
                            (gethash "result" (read-message stream-a)))))
          (socket-close socket-a)
          (socket-close socket-b))))))

(test requests-overlap-on-one-connection
  "A fast request is answered while a slow one on the same connection
is still running."
  (with-test-server (port)
    (multiple-value-bind (socket stream) (connect port)
      (unwind-protect
           (progn
             (initialize stream (token))
             (write-message stream (request 2 "slow"))
             (write-message stream (request 3 "ping"))
             (let ((first (read-message stream))
                   (second (read-message stream)))
               (is (= 3 (gethash "id" first)))
               (is (string= "pong" (gethash "result" first)))
               (is (= 2 (gethash "id" second)))
               (is (string= "slow-done" (gethash "result" second)))))
        (socket-close socket)))))

(test broadcast-reaches-ready-clients
  "A notification comes before the reply of the method that sent it,
and has no id."
  (with-test-server (port)
    (multiple-value-bind (socket stream) (connect port)
      (unwind-protect
           (progn
             (initialize stream (token))
             (write-message stream (request 2 "emit"))
             (let ((notification (read-message stream))
                   (reply (read-message stream)))
               (is (string= "event" (gethash "method" notification)))
               (is (null (gethash "id" notification)))
               (is (= 1 (gethash "n" (gethash "params" notification))))
               (is (string= "emitted" (gethash "result" reply)))))
        (socket-close socket)))))
