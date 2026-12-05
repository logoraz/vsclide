(defpackage :clide/tests/base/inspector
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:base-suite)
  (:import-from :clide/base/jsonrpc
                #:make-object)
  (:import-from :clide/tests/harness/slynk
                #:slynk-port
                #:session
                #:rpc
                #:result
                #:error-code
                #:with-ide
                #:connect-ide
                #:start-debugging
                #:debug-params
                #:finish-debugging)
  (:documentation "The inspector methods."))

(in-package :clide/tests/base/inspector)


;;; Code:

(in-suite base-suite)

;;; Inspector tests

(defun inspect-init (session code)
  "Inspect the value of CODE and return the content object."
  (result (rpc session "ide/inspect/init" (make-object "code" code))))

(defun part-of-kind (content kind)
  "Return the first part of CONTENT with KIND, or NIL."
  (find kind (gethash "parts" content)
        :key (lambda (part) (gethash "kind" part))
        :test #'string=))

(test inspect-a-list
  "A list is inspected into a title and parts, some of them values."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((content (inspect-init session "(list 1 2 3)")))
      (is (stringp (gethash "title" content)))
      (is (integerp (gethash "id" content)))
      (is (plusp (length (gethash "parts" content))))
      (is (part-of-kind content "value"))
      (is (member (gethash "more" content) '(t nil))))))

(test inspect-a-part-and-go-back
  "A value part can be inspected, and pop and next move in the history."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let* ((content (inspect-init session "(list (list 7 8) 2)"))
           (part (part-of-kind content "value"))
           (deeper (result (rpc session "ide/inspect/part"
                                (make-object "index"
                                             (gethash "index" part))))))
      (is (hash-table-p deeper))
      (is (string/= (gethash "title" content) (gethash "title" deeper)))
      (let ((back (result (rpc session "ide/inspect/pop"))))
        (is (string= (gethash "title" content) (gethash "title" back))))
      (let ((forward (result (rpc session "ide/inspect/next"))))
        (is (string= (gethash "title" deeper)
                     (gethash "title" forward)))))))

(test inspect-pop-at-the-start
  "There is nothing before the first object."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (inspect-init session "(list 1)")
    (is (eq 'null (result (rpc session "ide/inspect/pop"))))))

(test inspect-eval-and-describe
  "Code can be evaluated against the object, and the object described."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (inspect-init session "(list 1 2 3)")
    (is (eql 0 (search "3" (gethash "text"
                                    (result (rpc session "ide/inspect/eval"
                                                 (make-object
                                                  "code" "(length *)")))))))
    (is (plusp (length (gethash "text"
                                (result (rpc session
                                             "ide/inspect/describe"))))))))

(test inspect-reinspect-and-verbose
  "Refreshing and toggling verbosity return the object again."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((content (inspect-init session "(list 1 2 3)")))
      (is (hash-table-p (result (rpc session "ide/inspect/reinspect"))))
      (is (hash-table-p (result (rpc session "ide/inspect/toggleVerbose"))))
      (result (rpc session "ide/inspect/toggleVerbose"))
      (is (hash-table-p content)))))

(test inspect-range
  "More parts of a long object can be fetched."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (inspect-init session "(make-list 600 :initial-element 0)")
    (let ((more (result (rpc session "ide/inspect/range"
                             (make-object "from" 0 "to" 50)))))
      (is (plusp (length (gethash "parts" more))))
      (is (= 0 (gethash "start" more)))
      (is (member (gethash "more" more) '(t nil))))))

(test inspect-quit
  "Quitting forgets the history."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (inspect-init session "(list 1)")
    (is (eq 'null (result (rpc session "ide/inspect/quit"))))))

(test inspect-in-a-frame
  "From the debugger, values in a frame and the condition are inspected."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (multiple-value-bind (id open)
        (start-debugging session "(error \"locutus inspect\")")
      (let ((content (result (rpc session "ide/inspect/frame"
                                  (debug-params open "frame" 0
                                                     "code" "(list 4 5)")))))
        (is (hash-table-p content))
        (is (part-of-kind content "value")))
      (is (hash-table-p (result (rpc session "ide/inspect/condition"
                                     (debug-params open)))))
      (finish-debugging session id open))))

(test inspect-needs-a-connection
  "Inspector requests before connecting are not-connected errors."
  (with-ide (session slynk-port)
    (is (= -32002 (error-code
                   (rpc session "ide/inspect/init"
                        (make-object "code" "1")))))))
