(defpackage :clide/scheme/reader
  (:use :cl)
  (:import-from :clide/sexp/node
                #:make-node
                #:make-problem)
  (:export #:scan
           #:number-text-p)
  (:documentation "Scheme text read into nodes, without evaluating it.

Guile and Guix are read as well as the reports: bracket lists, #; and
#| |# and #! !# comments, #:keywords, #{symbols}#, and the prefixes of
syntax and of gexps (#' #` #, #~ #$ #$@ #+ #+@).  It is tolerant: text
that breaks off, or closes what was never open, is a node and a problem
and never an error.  The nodes are those of clide/sexp/node."))

(in-package :clide/scheme/reader)


;;; Code:

(defvar *text* "" "The text being scanned.")
(defvar *at* 0 "Where the scan is in *TEXT*.")
(defvar *problems* '() "The problems met, latest first.")

(defparameter *prefixes*
  '("#$@" "#+@" "#,@" ",@" "#~" "#$" "#+" "#'" "#`" "#," "'" "`" ",")
  "What quotes the form after it, longest first.")

(defparameter *directives*
  '("#!optional" "#!rest" "#!key" "#!default" "#!eof" "#!fold-case"
    "#!no-fold-case")
  "The words after #! that are no comment.")

(defun peek (&optional (ahead 0))
  "Return the character AHEAD of the scan, or NIL at the end."
  (let ((index (+ *at* ahead)))
    (and (< index (length *text*)) (char *text* index))))

(defun problem (kind &optional (position *at*))
  "Note the problem KIND at POSITION."
  (push (make-problem position kind) *problems*))

(defun whitespace-p (char)
  "True when CHAR is whitespace."
  (and char (member char '(#\Space #\Tab #\Newline #\Return #\Page)) t))

(defun delimiter-p (char)
  "True when CHAR ends a token."
  (or (null char) (whitespace-p char) (find char "()[]\";")))

(defun closer-p (char)
  "True when CHAR closes a list."
  (and char (find char ")]") t))

(defun starts-with (string)
  "True when the text at the scan begins with STRING."
  (let ((end (+ *at* (length string))))
    (and (<= end (length *text*))
         (string= string *text* :start2 *at* :end2 end))))


;;; Numbers

(defun digits-from (text start radix)
  "Return the position after the digits of RADIX that TEXT has at START."
  (or (position-if-not (lambda (char) (digit-char-p char radix))
                       text :start start)
      (length text)))

(defun real-text-p (text radix)
  "True when TEXT is a real number written in RADIX, with no prefix."
  (let ((i 0)
        (n (length text))
        (count 0))
    (when (and (< i n) (find (char text i) "+-"))
      (incf i))
    (let ((end (digits-from text i radix)))
      (incf count (- end i))
      (setf i end))
    (cond ((and (< i n) (char= (char text i) #\/))
           (let ((end (digits-from text (1+ i) radix)))
             (and (plusp count) (> end (1+ i)) (= end n))))
          (t
           (when (and (= radix 10) (< i n) (char= (char text i) #\.))
             (let ((end (digits-from text (1+ i) radix)))
               (incf count (- end i 1))
               (setf i end)))
           (when (and (= radix 10) (plusp count) (< i n)
                      (find (char text i) "eE"))
             (incf i)
             (when (and (< i n) (find (char text i) "+-"))
               (incf i))
             (let ((end (digits-from text i radix)))
               (when (= end i)
                 (return-from real-text-p nil))
               (setf i end)))
          (and (plusp count) (= i n))))))

(defun number-text-p (text)
  "True when TEXT is a number: decimal, rational or with an exponent,
with the prefixes of radix and exactness, or +inf.0, -inf.0 or +nan.0."
  (let ((radix 10)
        (start 0))
    (loop :while (and (< (1+ start) (length text))
                      (char= (char text start) #\#)
                      (find (char text (1+ start)) "xXbBoOdDeEiI"))
          :do (case (char-downcase (char text (1+ start)))
                (#\x (setf radix 16))
                (#\b (setf radix 2))
                (#\o (setf radix 8))
                (#\d (setf radix 10)))
              (incf start 2))
    (let ((body (subseq text start)))
      (and (plusp (length body))
           (or (member body '("+inf.0" "-inf.0" "+nan.0" "-nan.0")
                       :test #'string-equal)
               (real-text-p body radix))))))


;;; Skipped input

(defun skipped (start detail)
  "Return the node of skipped input from START to the scan, of DETAIL."
  (make-node :skipped start *at* '() detail))

(defun read-line-comment ()
  "Read a ; comment up to the end of its line."
  (let ((start *at*))
    (loop :while (and (peek) (char/= (peek) #\Newline))
          :do (incf *at*))
    (skipped start :line-comment)))

(defun read-block-comment (opener closer nests)
  "Read a comment from OPENER to CLOSER, which nests when NESTS."
  (let ((start *at*)
        (depth 1))
    (incf *at* (length opener))
    (loop :while (and (plusp depth) (peek))
          :do (cond ((and nests (starts-with opener))
                     (incf depth)
                     (incf *at* (length opener)))
                    ((starts-with closer)
                     (decf depth)
                     (incf *at* (length closer)))
                    (t (incf *at*))))
    (when (plusp depth)
      (problem :unterminated-comment start))
    (skipped start :block-comment)))

(defun read-token-end ()
  "Return where the token at the scan ends, a |symbol| being one token."
  (let ((i *at*)
        (barred nil))
    (loop :for char := (and (< i (length *text*)) (char *text* i))
          :while (and char (or barred (not (delimiter-p char))))
          :do (cond ((and barred (char= char #\\))
                     (incf i))
                    ((char= char #\|)
                     (setf barred (not barred))))
              (incf i))
    (min i (length *text*))))

(defun directive-p ()
  "True when the #! at the scan starts a directive, no comment."
  (let ((word (subseq *text* *at* (read-token-end))))
    (member word *directives* :test #'string=)))

(defun comment-ahead-p ()
  "True when a comment starts at the scan."
  (let ((char (peek)))
    (or (eql char #\;)
        (starts-with "#|")
        (starts-with "#;")
        (and (starts-with "#!") (not (directive-p))))))

(defun read-comment ()
  "Read the comment at the scan, which COMMENT-AHEAD-P found."
  (cond ((eql (peek) #\;) (read-line-comment))
        ((starts-with "#|") (read-block-comment "#|" "|#" t))
        ((starts-with "#!") (read-block-comment "#!" "!#" nil))
        (t (read-datum-comment))))

(defun read-trivia ()
  "Skip whitespace and read the comments at the scan, as a list of nodes."
  (let ((nodes '()))
    (loop
      (loop :while (whitespace-p (peek))
            :do (incf *at*))
      (if (comment-ahead-p)
          (push (read-comment) nodes)
          (return)))
    (nreverse nodes)))

(defun datum-ahead-p ()
  "True when a form starts at the scan."
  (let ((char (peek)))
    (and char (not (closer-p char)))))

(defun read-datum-comment ()
  "Read #; and the form it removes."
  (let ((start *at*))
    (incf *at* 2)
    (read-trivia)
    (if (datum-ahead-p)
        (read-datum)
        (problem :missing-form))
    (skipped start :datum-comment)))


;;; Forms

(defun read-string ()
  "Read the string at the scan."
  (let ((start *at*))
    (incf *at*)
    (loop
      (let ((char (peek)))
        (cond ((null char)
               (problem :unterminated-string start)
               (return))
              ((char= char #\\)
               (incf *at* 2))
              ((char= char #\")
               (incf *at*)
               (return))
              (t (incf *at*)))))
    (setf *at* (min *at* (length *text*)))
    (make-node :string start *at* '() nil)))

(defun read-children ()
  "Read the forms and comments at the scan, up to a closer or the end."
  (let ((children '()))
    (loop
      (setf children (revappend (read-trivia) children))
      (if (datum-ahead-p)
          (push (read-datum) children)
          (return)))
    (nreverse children)))

(defun read-container (kind opener-length closer)
  "Read a list or vector of KIND from the scan: OPENER-LENGTH characters
open it and CLOSER, a character, closes it."
  (let ((start *at*))
    (incf *at* opener-length)
    (let ((children (read-children))
          (char (peek)))
      (cond ((null char)
             (problem :unterminated-list start))
            ((char= char closer)
             (incf *at*))
            (t
             (problem :mismatched-closer)
             (incf *at*)))
      (make-node kind start *at* children nil))))

(defun prefix-at ()
  "Return the prefix that quotes the form at the scan, or NIL."
  (find-if #'starts-with *prefixes*))

(defun read-quote (prefix)
  "Read PREFIX and the form it quotes."
  (let ((start *at*))
    (incf *at* (length prefix))
    (let ((children (read-trivia)))
      (if (datum-ahead-p)
          (setf children (append children (list (read-datum))))
          (problem :missing-form))
      (make-node :quote start *at* children prefix))))

(defun read-character ()
  "Read the character #\\x or #\\name at the scan."
  (let ((start *at*))
    (incf *at* 2)
    (when (peek)
      (incf *at*))
    (loop :until (delimiter-p (peek))
          :do (incf *at*))
    (make-node :character start *at* '() nil)))

(defun read-extended-symbol ()
  "Read #{symbol}#, which Guile has for any name."
  (let* ((start *at*)
         (end (search "}#" *text* :start2 *at*)))
    (cond (end (setf *at* (+ end 2)))
          (t (problem :unterminated-symbol)
             (setf *at* (length *text*))))
    (make-node :symbol start *at* '() nil)))

(defun read-atom ()
  "Read the token at the scan as a number, a keyword or a symbol."
  (let* ((start *at*)
         (end (max (read-token-end) (1+ start)))
         (text (subseq *text* start (min end (length *text*)))))
    (setf *at* (min end (length *text*)))
    (make-node (cond ((number-text-p text) :number)
                     ((and (> (length text) 2)
                           (string= "#:" text :end2 2))
                      :keyword)
                     (t :symbol))
               start *at* '() nil)))

(defun read-datum ()
  "Read the form at the scan."
  (let ((char (peek))
        (prefix (prefix-at)))
    (cond ((char= char #\") (read-string))
          ((char= char #\() (read-container :list 1 #\)))
          ((char= char #\[) (read-container :list 1 #\]))
          (prefix (read-quote prefix))
          ((starts-with "#\\") (read-character))
          ((starts-with "#(") (read-container :vector 2 #\)))
          ((starts-with "#u8(") (read-container :vector 4 #\)))
          ((starts-with "#vu8(") (read-container :vector 5 #\)))
          ((starts-with "#{") (read-extended-symbol))
          (t (read-atom)))))

(defun scan (text &key features)
  "Scan TEXT as Scheme.  Return the top-level nodes, comments among
them, and the problems met, as two values.  FEATURES mean nothing to
Scheme and are ignored."
  (declare (ignore features))
  (let ((*text* text)
        (*at* 0)
        (*problems* '())
        (nodes '()))
    (loop
      (setf nodes (revappend (read-trivia) nodes))
      (cond ((null (peek))
             (return))
            ((closer-p (peek))
             (problem :unexpected-closer)
             (push (make-node :skipped *at* (1+ *at*) '() nil) nodes)
             (incf *at*))
            (t (push (read-datum) nodes))))
    (values (nreverse nodes) (nreverse *problems*))))
