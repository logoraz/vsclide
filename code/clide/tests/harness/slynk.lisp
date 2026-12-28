(defpackage :clide/tests/harness/slynk
  (:use :cl :5am)
  (:local-nicknames (:bt2 :bordeaux-threads-2))
  (:import-from :usocket
                #:socket-connect
                #:socket-close
                #:socket-shutdown
                #:socket-stream)
  (:import-from :clide/base/jsonrpc
                #:read-message
                #:write-message
                #:make-object)
  (:import-from :clide/base/server
                #:make-server
                #:start-server
                #:stop-server)
  (:import-from :clide/ide
                #:register-ide-methods)
  (:import-from :clide/base/debugger
                #:register-debugger-methods)
  (:import-from :clide/base/inspector
                #:register-inspector-methods)
  (:import-from :clide/base/language
                #:register-language-methods)
  (:import-from :clide/base/compiler
                #:register-compiler-methods)
  (:import-from :clide/base/macrostep
                #:register-macrostep-methods)
  (:import-from :clide/base/system
                #:register-system-methods)
  (:import-from :clide/base/stickers
                #:register-sticker-methods)
  (:export #:with-deadline
           #:*slynk-process*
           #:*slynk-port*
           #:*slynk-server-forms*
           #:start-slynk-process
           #:slynk-port
           #:shutdown-slynk
           #:with-slynk
           #:session
           #:note-p
           #:rpc
           #:send-request
           #:await-reply
           #:result
           #:error-code
           #:await-note
           #:forget-notes
           #:close-connections
           #:call-with-ide
           #:with-ide
           #:connect-ide
           #:eval-ide
           #:create-repl
           #:repl-send
           #:start-debugging
           #:debug-params
           #:finish-debugging
           #:compile-ide)
  (:documentation "Test fixtures."))

(in-package :clide/tests/harness/slynk)


;;; Code:


;;; Fixtures

(defmacro with-deadline ((socket seconds) &body body)
  "Run BODY, shutting SOCKET down after SECONDS so that a read blocked
on it fails instead of hanging the test run.  The watchdog is ended
with BODY, so that none is left sleeping."
  (let ((finished (gensym "FINISHED"))
        (watchdog (gensym "WATCHDOG")))
    `(let* ((,finished nil)
            (,watchdog
              (bt2:make-thread (lambda ()
                                 (sleep ,seconds)
                                 (unless ,finished
                                   (ignore-errors
                                    (socket-shutdown ,socket :io))))
                               :name "test-watchdog")))
       (unwind-protect (progn ,@body)
         (setf ,finished t)
         (ignore-errors (bt2:destroy-thread ,watchdog))))))

(defvar *slynk-process* nil
  "The process of the slynk server shared by all tests, once started.")

(defvar *slynk-port* nil
  "The port of the slynk server shared by all tests, once started.")

(defparameter *slynk-server-forms*
  '("(require :asdf)"
    "(push (pathname ~s) asdf:*central-registry*)"
    "(asdf:load-system \"slynk\")"
    "(progn (format t \"PORT ~~d~~%\"
                   (slynk:create-server :port 0 :dont-close t))
           (finish-output))"
    "(progn (read-line *standard-input* nil)
           (sb-ext:exit :abort t))")
  "Format controls for the forms of the slynk server process, each given
the directory of slynk.  It prints its port, then runs until its
standard input is closed.  Each is a form of its own because the reader
needs the package of the one before to exist.")

(defun start-slynk-process ()
  "Start a slynk server in an image of its own and return its process
and port.  It is a process, not threads of this image, so that its
threads never hold up the exit of the image that runs the tests."
  (let* ((directory (namestring (asdf:system-source-directory "slynk")))
         (process (uiop:launch-program
                   (list* sb-ext:*runtime-pathname* "--noinform"
                          "--non-interactive" "--no-userinit"
                          (loop :for form :in *slynk-server-forms*
                                :collect "--eval"
                                :collect (format nil form directory)))
                   :input :stream :output :stream :error-output nil))
         (line (read-line (uiop:process-info-output process) nil))
         (mark (and line (search "PORT " line))))
    (unless mark
      (uiop:terminate-process process :urgent t)
      (error "The slynk server did not start: ~s" line))
    (values process (parse-integer line :start (+ mark 5)))))

(defun slynk-port ()
  "Return the port of the shared slynk server, starting it on first use.
One server serves every test; SHUTDOWN-SLYNK ends it."
  (or *slynk-port*
      (multiple-value-bind (process port) (start-slynk-process)
        (setf *slynk-process* process
              *slynk-port* port))))

(defun shutdown-slynk ()
  "End the shared slynk server, if it was started, by closing the
standard input its process waits on."
  (when *slynk-process*
    (ignore-errors (close (uiop:process-info-input *slynk-process*)))
    (ignore-errors (uiop:wait-process *slynk-process*))
    (setf *slynk-process* nil
          *slynk-port* nil)))

(defmacro with-slynk ((port) &body body)
  "Run BODY with PORT bound to the port of the shared slynk server."
  `(let ((,port (slynk-port)))
     ,@body))

;;; IDE method tests
;;;
;;; These talk JSON-RPC to a clide server with the ide methods, as jekyl
;;; does, and the server talks slynk to the server started here.

(defstruct (session (:constructor make-session (socket stream)))
  "A test client of the clide server.  NOTES holds notifications that
arrived while waiting for something else."
  socket
  stream
  (next-id 1)
  (notes '()))

(defun note-p (message)
  "Return true when MESSAGE is a notification, not a reply."
  (and (gethash "method" message)
       (null (gethash "id" message))))

(defun rpc (session method &optional params)
  "Call METHOD on the clide server and return the reply object.
Notifications that arrive first are kept in SESSION."
  (let ((id (session-next-id session))
        (request (make-object "jsonrpc" "2.0" "method" method)))
    (incf (session-next-id session))
    (setf (gethash "id" request) id)
    (when params
      (setf (gethash "params" request) params))
    (write-message (session-stream session) request)
    (loop :for message := (read-message (session-stream session))
          :do (cond ((eq message :eof) (error "connection closed"))
                    ((note-p message)
                     (setf (session-notes session)
                           (append (session-notes session) (list message))))
                    ((eql id (gethash "id" message))
                     (return message))))))

(defun send-request (session method &optional params)
  "Send METHOD to the clide server without waiting; return the id.
Use AWAIT-REPLY for the reply."
  (let ((id (session-next-id session))
        (request (make-object "jsonrpc" "2.0" "method" method)))
    (incf (session-next-id session))
    (setf (gethash "id" request) id)
    (when params
      (setf (gethash "params" request) params))
    (write-message (session-stream session) request)
    id))

(defun await-reply (session id)
  "Return the reply to request ID, keeping notifications that come first."
  (loop :for message := (read-message (session-stream session))
        :do (cond ((eq message :eof) (error "connection closed"))
                  ((note-p message)
                   (setf (session-notes session)
                         (append (session-notes session) (list message))))
                  ((eql id (gethash "id" message))
                   (return message)))))

(defun result (reply)
  "Return the result of REPLY, checking that it is not an error."
  (is (null (gethash "error" reply)) "Unexpected error reply: ~a"
      (let ((error-object (gethash "error" reply)))
        (and error-object (gethash "message" error-object))))
  (gethash "result" reply))

(defun error-code (reply)
  "Return the error code of REPLY, or NIL when it is not an error."
  (let ((error-object (gethash "error" reply)))
    (and error-object (gethash "code" error-object))))

(defun await-note (session method &optional (test (constantly t)))
  "Return the first notification of METHOD whose params pass TEST,
reading more messages when none is kept.  It is removed from SESSION."
  (flet ((matches (message)
           (and (equal method (gethash "method" message))
                (funcall test (gethash "params" message)))))
    (loop
      (let ((found (find-if #'matches (session-notes session))))
        (when found
          (setf (session-notes session)
                (remove found (session-notes session)))
          (return found)))
      (let ((message (read-message (session-stream session))))
        (when (eq message :eof)
          (error "connection closed while waiting for ~a" method))
        (when (note-p message)
          (setf (session-notes session)
                (append (session-notes session) (list message))))))))

(defun forget-notes (session method)
  "Drop the kept notifications of METHOD."
  (setf (session-notes session)
        (remove method (session-notes session)
                :key (lambda (message) (gethash "method" message))
                :test #'equal)))

(defun close-connections (hub)
  "Close every REPL and every slynk connection HUB holds, so that no
reader or REPL thread outlives the test that opened it, and the image
can exit at once."
  (dolist (ide (bt2:with-lock-held
                   ((clide/base/hub::hub-lock hub))
                 (loop :for ide :being :the :hash-values
                         :of (clide/base/hub::hub-connections hub)
                       :collect ide)))
    (dolist (id (bt2:with-lock-held
                    ((clide/base/hub::ide-lock ide))
                  (loop :for id :being :the :hash-keys
                          :of (clide/base/hub::ide-repls ide)
                        :collect id)))
      (ignore-errors
       (clide/ide::close-repl ide (make-object "replId" id))))
    (ignore-errors (clide/ide::disconnect ide))))

(defun call-with-ide (function)
  "Call FUNCTION with a session on a clide server and the port of a
slynk server, the first here and the second in a process of its own,
then close the connections made and stop the clide server."
  (with-slynk (slynk-port)
    (let* ((server (make-server :token "locutus-token"))
           (hub (register-ide-methods server)))
      (register-debugger-methods hub)
      (register-inspector-methods hub)
      (register-language-methods hub)
      (register-compiler-methods hub)
      (register-macrostep-methods hub)
      (register-system-methods hub)
      (register-sticker-methods hub)
      (let* ((socket (socket-connect "127.0.0.1" (start-server server)
                                     :element-type '(unsigned-byte 8)))
             (session (make-session socket (socket-stream socket))))
        (unwind-protect
             (with-deadline (socket 90)
               (rpc session "initialize"
                    (make-object "token" "locutus-token"))
               (funcall function session slynk-port))
          (close-connections hub)
          (ignore-errors (socket-close socket))
          (stop-server server))))))

(defmacro with-ide ((session slynk-port) &body body)
  "Run BODY with SESSION on a clide server and SLYNK-PORT the port of a
slynk server it can connect to."
  `(call-with-ide (lambda (,session ,slynk-port)
                    (declare (ignorable ,slynk-port))
                    ,@body)))

(defun connect-ide (session slynk-port)
  "Send ide/connect for SLYNK-PORT and return the result."
  (result (rpc session "ide/connect" (make-object "port" slynk-port))))

(defun eval-ide (session code &optional package)
  "Send ide/eval for CODE and return the result object."
  (let ((params (make-object "code" code)))
    (when package
      (setf (gethash "package" params) package))
    (result (rpc session "ide/eval" params))))

;;; REPL tests

(defun create-repl (session)
  "Create a REPL, wait for its first prompt and return its id."
  (let ((id (gethash "replId" (result (rpc session "ide/repl/create")))))
    (await-note session "ide/repl/prompt")
    id))

(defun repl-send (session id text)
  "Send TEXT to REPL ID, after dropping prompts seen so far."
  (forget-notes session "ide/repl/prompt")
  (result (rpc session "ide/repl/send"
               (make-object "replId" id "text" text))))

;;; Debugger tests

(defun start-debugging (session code)
  "Evaluate CODE with the debugger on, wait for the debugger to open
and return the request id of the evaluation and the open params."
  (let* ((id (send-request session "ide/eval"
                           (make-object "code" code "debug" t)))
         (note (await-note session "ide/debug/open")))
    (values id (gethash "params" note))))

(defun debug-params (open &rest pairs)
  "Return request params for the debugger named by the OPEN params,
with PAIRS added."
  (let ((params (make-object "threadId" (gethash "threadId" open))))
    (loop :for (key value) :on pairs :by #'cddr
          :do (setf (gethash key params) value))
    params))

(defun finish-debugging (session id open)
  "Quit the debugger of OPEN and return the reply to evaluation ID."
  (result (rpc session "ide/debug/quit" (debug-params open)))
  (await-note session "ide/debug/return")
  (await-reply session id))

;;; Compiler tests

(defun compile-ide (session code &key (position 0) file package debug)
  "Send ide/compile and return the result object."
  (let ((params (make-object "code" code "position" position)))
    (when file
      (setf (gethash "file" params) file))
    (when package
      (setf (gethash "package" params) package))
    (when debug
      (setf (gethash "debug" params) debug))
    (result (rpc session "ide/compile" params))))
