(defpackage :clide/tests/harness/server
  (:use :cl :5am)
  (:import-from :bordeaux-threads-2
                #:make-thread)
  (:import-from :usocket
                #:socket-connect
                #:socket-close
                #:socket-stream)
  (:import-from :clide/base/jsonrpc
                #:read-message
                #:write-message
                #:make-object)
  (:import-from :clide/base/server
                #:make-server
                #:register-method
                #:start-server
                #:stop-server)
  (:export #:token
           #:connect
           #:request
           #:call
           #:initialize
           #:error-code
           #:define-in-user
           #:in-thread
           #:with-test-client)
  (:documentation "Test fixtures."))

(in-package :clide/tests/harness/server)


;;; Code:


(defun token ()
  "Return the session token used by the test server."
  "locutus-token")

(defun connect (port)
  "Open a binary client connection to PORT.  Return the socket and its
stream."
  (let ((socket (socket-connect "127.0.0.1" port
                                :element-type '(unsigned-byte 8))))
    (values socket (socket-stream socket))))

(defun request (id method &optional params)
  "Return a request object for ID, METHOD and optional PARAMS."
  (let ((message (make-object "jsonrpc" "2.0" "id" id "method" method)))
    (when params
      (setf (gethash "params" message) params))
    message))

(defun call (stream id method &optional params)
  "Send a request on STREAM and return the reply."
  (write-message stream (request id method params))
  (read-message stream))

(defun initialize (stream token)
  "Send initialize with TOKEN on STREAM and return the reply."
  (call stream 1 "initialize" (make-object "token" token)))

(defun error-code (reply)
  "Return the error code in REPLY, or NIL when it is not an error."
  (let ((error-object (gethash "error" reply)))
    (and error-object (gethash "code" error-object))))

;;; Commands

(defun define-in-user (text)
  "Evaluate the form in TEXT in the package of the user's config."
  (let ((*package* (find-package :clide-user)))
    (eval (read-from-string text))))

;;; Calls to the client

(defun in-thread (function)
  "Run FUNCTION in a thread and return the thread, which returns
(:OK VALUE) or, when FUNCTION signals an error, (:ERROR CONDITION)."
  (make-thread (lambda ()
                 (handler-case (list :ok (funcall function))
                   (error (condition) (list :error condition))))))

(defmacro with-test-client ((server stream) &body body)
  "Run BODY with SERVER, started, with ping, and with a client that has
completed the handshake on STREAM, a binary stream."
  (let ((port (gensym "PORT")) (socket (gensym "SOCKET")))
    `(let* ((,server (let ((made (make-server :token (token))))
                       (register-method made "ping"
                                        (lambda (params)
                                          (declare (ignore params))
                                          "pong"))
                       made))
            (,port (start-server ,server)))
       (unwind-protect
            (multiple-value-bind (,socket ,stream) (connect ,port)
              (unwind-protect
                   (progn (initialize ,stream (token))
                          (sleep 0.2)
                          ,@body)
                (socket-close ,socket)))
         (stop-server ,server)))))
